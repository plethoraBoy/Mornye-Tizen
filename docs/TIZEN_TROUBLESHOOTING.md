# Mornye Tizen TV Troubleshooting

## Build issues

### "flutter-tizen command not found"

Add flutter-tizen to your PATH:

```powershell
$env:PATH = "C:\flutter-tizen\bin;" + $env:PATH
```

Or install it permanently through Windows environment variables.

### "A newer version of the .NET SDK is required"

Install .NET SDK 8.0 or later:

```powershell
winget install Microsoft.DotNet.SDK.8
```

Then restart your terminal.

### "Project Tizen.Flutter.Embedding is not compatible with tizen10"

The `TargetFramework` in `tizen/Runner.csproj` must match a framework version
supported by `Tizen.Flutter.Embedding` (netstandard2.0, tizen40, tizen80, tizen90).
Use `tizen90` for Tizen Studio 10.0:

```xml
<TargetFramework>tizen90</TargetFramework>
```

### TPK build fails with .NET restore errors

Ensure the Flutter-Tizen embedder is available:

```powershell
flutter-tizen doctor
```

Check that `$(FlutterEmbeddingPath)` resolves correctly in the build.

## Installation issues

### "Manifest error [118, -7]"

The TV package manager rejects the `tizen-manifest.xml`. Causes found by
bisection (2026-12-21, UA50U8500HULXL / Tizen 10.0):

1. **Wrong privilege element form** — privileges must use the wrapper form
   with text content, NOT the attribute form:

   ```xml
   <!-- WRONG (rejected) -->
   <privilege name="http://tizen.org/privilege/internet"/>

   <!-- CORRECT -->
   <privileges>
       <privilege>http://tizen.org/privilege/internet</privilege>
   </privileges>
   ```

2. **Nonexistent privilege names** — `audiocontrol` and `volumecontrol`
   do not exist in the Tizen 10 privilege list
   (`platforms/tizen-10.0/common/privileges/privilege-dotnet.properties`).
   Only declare privileges listed there (valid examples: `internet`,
   `network.get`, `mediastorage`, `externalstorage`).

3. Proven-good values for real TVs (from a working dotnet streaming app):
   `api-version="8.0"`, `<profile name="tv"/>`, `launch_mode="single"`.
   The flutter-tizen template values (`6.0`/`common`, no privileges) also
   install, but without the `internet` privilege the app has no network.

To debug install failures, compare against a known-working TPK manifest
and verify which step fails: certificate check (~20%) runs before manifest
validation (~60%), so a manifest error surfacing means signing passed.

### "Check certificate error"

The author certificate used to sign the TPK is not registered on the target
device.

**On an emulator:**
1. Open Tizen Studio Certificate Manager
2. Create or import an author certificate
3. Register it on the emulator device
4. Rebuild the TPK with that certificate's security profile
5. Reinstall

**On a physical TV:**
1. Enable Developer Mode on the TV (enter `12345` in App Settings)
2. Register the TV with your author certificate via Tizen Studio
3. Install using `sdb install`

### "sdb: command not found"

Add Tizen Studio tools to your PATH:

```powershell
$env:PATH = "C:\tizen-studio\tools;" + $env:PATH
```

## Runtime issues

### App launches but no audio

1. Verify the Tizen manifest declares the `audiocontrol` privilege
2. Check that the audio engine is initialized before playback
3. Verify the stream URL is accessible from the TV's network
4. Check TV volume is not muted

### Playback stops when navigating screens

Ensure a single authoritative playback session is maintained across routes.
Do not create multiple `MusicPlayerHandler` instances.

### Search returns no results

1. Verify network connectivity on the TV
2. Check that the provider extensions are initialized
3. Verify the stream resolver can reach the provider APIs

### Remote control keys not working

1. Verify `TvNavigation` focus handling is active
2. Check that all interactive widgets are focusable
3. Verify media keys (Play/Pause, Next, Previous) are handled

### "App won't install on physical TV"

1. Enable Developer Mode on the TV
2. Connect the TV and host PC to the same network
3. Register the TV's DUID with your author certificate
4. Use `sdb connect <TV-IP>` then `sdb install <tpk>`

## No-download verification

To verify no complete track is saved during streaming:

1. Record disk usage before playback: `sdb shell "df -h"`
2. Play a track for several minutes
3. Record disk usage again
4. Disk usage should remain stable (only temporary buffer changes)

## Getting help

- Flutter-Tizen issues: https://github.com/flutter-tizen/flutter-tizen/issues
- Samsung Tizen forums: https://developer.samsung.com/forums
- Tizen documentation: https://docs.tizen.org
