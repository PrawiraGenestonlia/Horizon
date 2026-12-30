<img src="../Artwork/Horizon.iconset/icon_128x128@2x.png" alt="A warm sun on the horizon above two pale reflections" width="80">

# Horizon · Your Mac at home

A person checking in from their phone should be able to tell whether their Mac needs attention before they open its desktop. Give the Mac a recognizable presence, make the current state clear, then offer the next action.

<img src="dashboard.png" width="740" alt="Overview shows a Mac ready to connect. Device access explains when Monitor and Desktop are available.">

## Color and light

Use a quiet white or navy reading surface. Keep the main sentence in ink. Use the system accent for native Mac controls and the shared action color for custom controls. Keep text on solid surfaces. The [shared palette](../Sources/App/HorizonPalette.swift) defines the app and widget colors.

| Role | Light | Dark |
| --- | --- | --- |
| Canvas | `#FCFDFC` | `#111D2C` |
| Panel | `#EFF3F7` | `#19293D` |
| Heading and body | `#142539` | `#F1F6FC` |
| Supporting text | `#536276` | `#ADBDD0` |
| Custom actions | `#2357B9` | `#99BEFF` |
| Primary button text | `#FFFFFF` | `#111D2C` |

Pair a symbol and a short label with each state. Green indicates a good reading, amber calls for review and red identifies critical heat or a destructive action. Keep missing data neutral.

## The Horizon mark

Use the [master drawing](../Sources/Core/Brand.swift) for the app and icons. A warm semicircle sits on a long line above two shorter reflections. Use the monochrome template for the menu bar. Leave the mark unchanged when health or availability changes.

## Movement and layout

- Use the minute marks only for observed history. Keep the partial minute in the live reading. Let the data change without shifting the list.
- Crossfade a changed status symbol once. Keep keyboard focus, words and history selection immediate. Respect Reduce Motion and let names and controls wrap at larger sizes.
- For one paired Mac, put the device name above the actions. Give **Open Desktop** and **Monitor** separate targets. A monitoring-only device gets **Monitor** as its main action.
- During sharing, keep **Stop Sharing** visible and Mac health within reach. Keep the remote image free of decorative tints.

## Writing and screenshots

Use the wording on the button when explaining the next step. Write “Choose Show Code on your Mac” and “Scan Mac Code” on the phone. A saved Mac can be offline. Say “Paired Mac” until discovery confirms proximity. Use “Live” only for current readings and give saved readings a time.

Use fictional names and sample readings in the [product tour](index.html). Leave real pairing codes, network addresses, personal files and customer names out of images. Verify both appearances, large text, a long device name and reduced motion using the [contributor checks](../CONTRIBUTING.md#run-the-checks).
