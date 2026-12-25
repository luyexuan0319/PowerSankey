# PowerSankey

See where your Mac's power comes from and where it goes.

PowerSankey is a read-only macOS menu bar app that visualizes live power distribution in a Sankey diagram: from power adapters and the battery, through the Mac, to the chip, display, and other loads. It reads available power data without changing charging settings.

## Features

- Live power flow, including battery charging and discharging and multiple available inputs.
- Measured component breakdown and an explicitly unmetered balance when separate sensor readings are unavailable.
- Localized English, Simplified Chinese, and Traditional Chinese interfaces.
- A monochrome menu bar icon that follows the system appearance.

## Download

Download the notarized macOS ZIP from the [latest release](https://github.com/luyexuan0319/PowerSankey/releases/latest). Unzip it, move `PowerSankey.app` into Applications, open it, and click its menu bar icon.

The app supports macOS 12 Monterey or later. Native Liquid Glass requires macOS 26 or later. The release includes both Apple silicon and Intel architectures; Apple silicon has been tested, but Intel hardware has not been tested.

## Build from source

Requirements: macOS and Xcode or its command-line tools with the macOS 26 SDK or newer.

```sh
git clone https://github.com/luyexuan0319/PowerSankey.git
cd PowerSankey
./build.sh --universal
```

The app is created at `dist/PowerSankey.app`. Omit `--universal` to build for the host architecture. Local builds are ad-hoc signed; use the notarized release for ordinary installation.

## Run the tests

```sh
./test.sh
```

The standalone regression tests cover power calculations, flow layout, visibility, localization, and animation envelopes. Neither script opens the menu bar app.

## Source layout

- `Sources/`: Objective-C and Swift app code.
- `Resources/`: icons, app metadata, and localized strings.
- `Tests/`: standalone regression tests.
- `build.sh` and `test.sh`: build and test entry points.

The main branch contains the source of the published v1.0.2 release. For that exact release, use the separately uploaded [PowerSankey-1.0.2-Source.zip](https://github.com/luyexuan0319/PowerSankey/releases/download/v1.0.2/PowerSankey-1.0.2-Source.zip). GitHub's automatically generated archives for older tags may contain only the earlier repository snapshot.

## License

The PowerSankey source code and accompanying documentation are licensed under the [MIT License](LICENSE). Third-party material remains subject to its original license; see [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt) for attribution. This license does not grant trademark rights.
