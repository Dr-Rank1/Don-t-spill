# Don-t-spill

**Don't Spill** is a physics-driven portrait Android game built in Flutter. You play as **Baraka**, a Nairobi waiter carrying brimming drinks through chaotic places: **ROLL** balances the tray and **PITCH** controls walking pace.

## Documentation
- [Game Bible](docs/GAME_BIBLE.md)
- [Dependencies](docs/DEPENDENCIES.md)
- [Roadmap / TODO](docs/TODO.md)
- [Changelog](CHANGELOG.md)

## Running & Testing

### Chrome (Debug Tilt Controls)
```bash
flutter run -d chrome --dart-define=TILT=debug
```
Keyboard controls: `A`/`D` or `Left`/`Right` = roll, `W`/`S` or `Up`/`Down` = pitch, `R` = center. On-screen drag sliders are also provided.

### Android Debug APK
```bash
flutter build apk --debug
```

### Static Analysis & Tests
```bash
flutter analyze
```
Note on Windows when the workspace directory contains an apostrophe (`Don't spill`): Flutter 3.47.2's test bootstrapper writes an unescaped single-quoted URI in `listener.dart`. Run `flutter test` via a temporary `subst` drive mapping:
```powershell
subst Y: .
Push-Location Y:\
flutter test
Pop-Location
subst Y: /D
```
