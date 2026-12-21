using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using Tizen.Flutter.Embedding;
using Tizen.Multimedia;

namespace Runner
{
    /// <summary>
    /// Mornye's audio engine on Tizen TV. Plays online streams and local
    /// files through the TV's multimedia player (the platform's audio path and
    /// hardware volume), one player per Dart deck id.
    ///
    /// Channel: com.zarz.mornye/tizen_audio (StandardMethodCodec).
    /// Dart to native: method name, then [playerId, ...args].
    /// Native to Dart: "event" with a map {playerId, type, ...}.
    /// </summary>
    public class TizenAudioPlugin : IFlutterPlugin
    {
        private const string ChannelName = "com.zarz.mornye/tizen_audio";

        private readonly Dictionary<string, Player> _players = new Dictionary<string, Player>();
        private readonly HashSet<string> _prepared = new HashSet<string>();
        private readonly HashSet<string> _pendingPlay = new HashSet<string>();
        private MethodChannel _channel;

        public void OnAttachedToEngine(IFlutterPluginBinding binding)
        {
            _channel = new MethodChannel(
                ChannelName,
                StandardMethodCodec.Instance,
                binding.BinaryMessenger);
            _channel.SetMethodCallHandler(HandleMethodCall);
        }

        public void OnDetachedFromEngine()
        {
            _channel?.SetMethodCallHandler(null);
            _channel = null;
            foreach (var player in _players.Values)
            {
                try { player.Dispose(); } catch { }
            }
            _players.Clear();
        }

        private void SendEvent(string playerId, string type, object value = null)
        {
            var message = new Dictionary<string, object>
            {
                ["playerId"] = playerId,
                ["type"] = type,
            };
            if (value != null) message["value"] = value;
            try { _channel?.InvokeMethod("event", message); } catch { }
        }

        private object HandleMethodCall(MethodCall call)
        {
            // The codec may hand the list over as List<object>, object[] or
            // another sequence, so collect it instead of casting.
            var arguments = new List<object>();
            var raw = call.Arguments;
            if (!(raw is string) && raw is System.Collections.IEnumerable sequence)
            {
                foreach (var item in sequence)
                {
                    arguments.Add(item);
                }
            }
            var playerId = arguments.Count > 0
                ? arguments[0] as string ?? string.Empty
                : string.Empty;
            try
            {
                switch (call.Method)
                {
                    case "setSource":
                        // Preparing takes long; the outcome arrives as events.
                        _ = SetSourceAsync(playerId,
                            arguments.Count > 1 ? arguments[1] as string : null,
                            arguments.Count > 2 && arguments[2] as string == "file");
                        return null;
                    case "play":
                        if (TryGet(playerId, out var playPlayer))
                        {
                            // A play request can arrive while the source is
                            // still preparing; it starts once prepared.
                            if (_prepared.Contains(playerId)) playPlayer.Start();
                            else _pendingPlay.Add(playerId);
                        }
                        return null;
                    case "pause":
                        if (TryGet(playerId, out var pausePlayer)) pausePlayer.Pause();
                        return null;
                    case "stop":
                        if (TryGet(playerId, out var stopPlayer)) stopPlayer.Stop();
                        return null;
                    case "seek":
                        if (arguments.Count > 1 && TryGet(playerId, out var seekPlayer))
                        {
                            _ = SeekAsync(seekPlayer, Convert.ToInt32(arguments[1]));
                        }
                        return null;
                    case "volume":
                        if (arguments.Count > 1 && TryGet(playerId, out var volumePlayer))
                        {
                            volumePlayer.Volume = Convert.ToSingle(arguments[1]);
                        }
                        return null;
                    case "position":
                        if (TryGet(playerId, out var posPlayer) &&
                            IsPlayable(posPlayer.State))
                        {
                            return (long)posPlayer.GetPlayPosition();
                        }
                        return 0L;
                    case "duration":
                        if (TryGet(playerId, out var durPlayer) &&
                            IsPlayable(durPlayer.State))
                        {
                            return (long)durPlayer.StreamInfo.GetDuration();
                        }
                        return 0L;
                    case "dispose":
                        DisposePlayer(playerId);
                        return null;
                    default:
                        return null;
                }
            }
            catch (Exception error)
            {
                SendEvent(playerId, "error", error.Message);
                throw;
            }
        }

        private async Task SeekAsync(Player player, int positionMs)
        {
            try { await player.SetPlayPositionAsync(positionMs, true); }
            catch (Exception error) { SendEvent(string.Empty, "error", error.Message); }
        }

        private static bool IsPlayable(PlayerState state) =>
            state == PlayerState.Ready ||
            state == PlayerState.Paused ||
            state == PlayerState.Playing;

        private bool TryGet(string playerId, out Player player) =>
            _players.TryGetValue(playerId, out player);

        private async Task<object> SetSourceAsync(string playerId, string source, bool isFile)
        {
            try
            {
                DisposePlayer(playerId);
                var player = new Player();
                _players[playerId] = player;
                player.PlaybackCompleted += (sender, args) =>
                    SendEvent(playerId, "completed");
                player.ErrorOccurred += (sender, args) =>
                    SendEvent(playerId, "error", args.ToString());
                var uri = isFile && !source.Contains("://")
                    ? new Uri("file://" + source)
                    : new Uri(source);
                player.SetSource(new MediaUriSource(uri.ToString()));
                Console.WriteLine($"[TizenAudio] source set: {uri}");
                await player.PrepareAsync();
                Console.WriteLine($"[TizenAudio] prepared, state={player.State}");
                _prepared.Add(playerId);
                SendEvent(playerId, "duration", (long)player.StreamInfo.GetDuration());
                SendEvent(playerId, "prepared");
                SendEvent(playerId, "state", player.State.ToString());
                if (_pendingPlay.Remove(playerId))
                {
                    player.Start();
                    Console.WriteLine($"[TizenAudio] started, state={player.State}");
                    SendEvent(playerId, "state", player.State.ToString());
                }
            }
            catch (Exception error)
            {
                Console.WriteLine($"[TizenAudio] setSource failed: {error}");
                SendEvent(playerId, "error", error.Message);
                DisposePlayer(playerId);
            }
            return null;
        }

        private void DisposePlayer(string playerId)
        {
            _prepared.Remove(playerId);
            _pendingPlay.Remove(playerId);
            if (!_players.TryGetValue(playerId, out var player)) return;
            _players.Remove(playerId);
            try { player.Dispose(); } catch { }
        }
    }
}
