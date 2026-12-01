# SnowTale

[简体中文](README.md)

SnowTale brings snow, Christmas lights, and desktop companions to macOS 13.0 or later. Builds support both Apple Silicon and Intel Macs.

Snow accumulates on windows, the Dock, and the bottom of the screen. You can roll snowballs, build snowmen, control a snowplow, and add Christmas trees and companions. Rudolph leads four pairs of reindeer in Santa’s flyby. SnowTale also includes five Christmas tracks, local audio import, and a festive cabin screen saver.

## Install and use

Download a signed and Apple-notarized `SnowTale.dmg` from Releases. Open the disk image and drag SnowTale into Applications. If macOS blocks the app, stop the installation and check for a signed, notarized release.

Click the snowflake in the menu bar to open Snow, Festive, Music, and General settings. Press `Esc` or click outside the panel to close it. Right-click the snowflake for quick actions. Open at Login and the screen saver are under General.

Under **General → Display & Energy → Animation Frame Rate**, choose Automatic, Fixed 30 FPS, Fixed 60 FPS, or Energy Saver. Automatic targets 20 FPS for background snow, 30 for flybys and snowplows, and 60 during direct interaction. It follows macOS Low Power Mode. Energy Saver targets 15, 20, and 30 FPS respectively and reduces snow and effects. The choice is saved and applies to both the desktop and screen saver.

## Language

Click the snowflake in the menu bar and open **General → App Language**. Choose Follow System, English, or Simplified Chinese. Changes apply immediately and are saved across launches. Follow System uses your macOS language preferences. Missing translations fall back to English.

For terminal launches, set `SNOWTALE_LANGUAGE` to `en` or `zh-Hans`. The same variable selects the language of the DMG installation artwork at build time. The artwork defaults to English.

## Build from source

Install the Xcode Command Line Tools with `xcode-select --install`.

- Run `zsh make-app.sh` to build a universal app in `~/Applications`.
- Run `zsh build.sh` to compile and run the app for your Mac's architecture.
- Run `bash make-dmg.sh --local` to build a local test disk image.

A release disk image requires Xcode, a Developer ID Application identity in `SNOWTALE_SIGN_IDENTITY`, and a `notarytool` keychain profile name in `SNOWTALE_NOTARY_PROFILE`. Run `bash make-dmg.sh` in a graphical session to build, sign, notarize, staple, and verify the release image.

## Add a translation

Create a language-tagged folder such as `fr.lproj` inside Resources. Use `en.lproj` as the template. [Translation resources](Resources)

- `Localizable.strings` holds ordinary text for the app, CLI, and installer.
- `Localizable.stringsdict` holds plural rules for durations and the Christmas countdown.

Keep the message keys and format arguments intact. The app's language menu, CLI, and build scripts discover locale folders automatically. Validate tables with `plutil -lint Resources/*.lproj/*.strings*`, then launch with `SNOWTALE_LANGUAGE` set to the new tag and check the layout.

## License and credits

SnowTale is licensed under the [MIT License](LICENSE). The desktop snow concept was inspired by [WINTER_IS_COMING](https://github.com/yike-shi/WINTER_IS_COMING). Built-in music by [Kevin MacLeod](https://incompetech.com/) is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
