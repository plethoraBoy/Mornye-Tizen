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

        private async Task<object> HandleMethodCall(MethodCall call)
        {
            var arguments = call.Arguments as List<object>;
            var playerId = arguments != null && arguments.Count > 0
                ? arguments[0] as string ?? string.Empty
                : string.Empty;
            try
            {
                switch (call.Method)
                {
                    case "setSource":
                        return SetSourceAsync(playerId,
                            arguments[1] as string,
                            arguments[2] as string == "file");
                    case "play":
                        if (TryGet(playerId, out var playPlayer)) playPlayer.Start();
                        return Task.FromResult<object>(null);
                    case "pause":
                        if (TryGet(playerId, out var pausePlayer)) pausePlayer.Pause();
                        return Task.FromResult<object>(null);
                    case "stop":
                        if (TryGet(playerId, out var stopPlayer)) stopPlayer.Stop();
                        return Task.FromResult<object>(null);
                    case "seek":
                        if (TryGet(playerId, out var seekPlayer))
                        {
                            await seekPlayer.SetPlayPositionAsync(
                                Convert.ToInt32(arguments[1]), true);
                        }
                        return null;
                    case "volume":
                        if (TryGet(playerId, out var volumePlayer))
                        {
                            volumePlayer.Volume = Convert.ToSingle(arguments[1]);
                        }
                        return Task.FromResult<object>(null);
                    case "position":
                        return Task.FromResult<object>(
                            TryGet(playerId, out var posPlayer)
                                ? (object)(long)posPlayer.GetPlayPosition()
                                : 0L);
                    case "duration":
                        return Task.FromResult<object>(
                            TryGet(playerId, out var durPlayer)
                                ? (object)(long)durPlayer.StreamInfo.GetDuration()
                                : 0L);
                    case "dispose":
                        DisposePlayer(playerId);
                        return Task.FromResult<object>(null);
                    default:
                        return Task.FromResult<object>(null);
                }
            }
            catch (Exception error)
            {
                SendEvent(playerId, "error", error.Message);
                throw;
            }
        }

        private bool TryGet(string playerId, out Player player) =>
            _players.TryGetValue(playerId, out player);

        private async Task<object> SetSourceAsync(string playerId, string source, bool isFile)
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
            await player.PrepareAsync();
            SendEvent(playerId, "duration", (long)player.StreamInfo.GetDuration());
            SendEvent(playerId, "prepared");
            return null;
        }

        private void DisposePlayer(string playerId)
        {
            if (!_players.TryGetValue(playerId, out var player)) return;
            _players.Remove(playerId);
            try { player.Dispose(); } catch { }
        }
    }
}
