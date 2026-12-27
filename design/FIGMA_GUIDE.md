# Figma handoff guide

1. Create a Figma design file and a 390 × 844 px mobile frame.
2. Drag `SmartMesh_Home.svg` onto the canvas. Figma imports it as vector artwork; ungroup it to edit vector parts. Recreate text and controls as native Figma layers for best editability.
3. Create color and text styles from `tokens.json`.
4. Use Auto Layout for cards, action tiles and bottom navigation.

## Home layout
- Safe area top: 24 px; horizontal margin: 18 px
- Header: brand mark, title and notifications
- Network status card
- Emergency hero and explicit SOS confirmation state
- 3-column quick action grid
- Nearby device card
- Bottom navigation

## Components / variants
- Button / Primary / Default
- Button / SOS / Confirm
- Card / Network / Active | Disconnected
- ActionTile / Chat | Location | Broadcast | Devices | History | Connect
- Navigation / Selected | Default
- StatusDot / Online | Offline

## Prototype links
SOS → confirmation overlay → sent state; Chat → compose → History; Location → permission → shared state; Devices → peer list; Connect → connecting → active/error.

Use labels with icons, do not rely on color alone, and confirm before SOS.
