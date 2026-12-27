# SmartMesh: Offline Emergency Communication System

## Abstract
SmartMesh is an Android-first academic prototype for exchanging emergency messages between nearby phones without mobile data or internet access. It uses peer-to-peer discovery, local SQLite storage and optional GPS coordinates. Message IDs and a time-to-live (TTL) value support duplicate suppression and best-effort forwarding across currently connected peers.

## 1. Introduction
During disasters or network outages, cellular and internet services may become unavailable. SmartMesh explores a supplementary local communication path using nearby devices.

## 2. Problem statement
Most conventional messaging apps rely on internet infrastructure. When that infrastructure fails, people may be unable to share safety updates or request help. A peer-to-peer application can provide a limited alternative within radio range.

## 3. Objectives
- Discover and connect nearby SmartMesh devices.
- Exchange chat, SOS, broadcast and location messages.
- Store received and sent messages locally.
- Relay messages to connected peers using IDs and TTL.
- Provide an emergency-focused mobile interface.

## 4. System architecture
Presentation: Flutter UI. Transport: Android Nearby Connections using P2P_CLUSTER. Message envelope: JSON with ID, sender, type, body, timestamp, optional coordinates and TTL. Storage: SQLite on each phone.

### Message flow
1. Sender creates a message with unique ID and TTL.
2. Message is saved locally and sent to connected peers.
3. Receiver checks the ID, stores unseen messages and ignores duplicates.
4. Receiver decreases TTL and forwards to other connected peers.

## 5. Main modules
Dashboard, nearby device discovery, offline chat, SOS alert, emergency broadcast, GPS coordinate sharing, message history and settings.

## 6. Technologies
Flutter, Dart, Android Nearby Connections, SQLite, Permission Handler, Geolocator, Android Studio and Figma.

## 7. Advantages
Offline peer-to-peer payload exchange, local history, simple emergency interface and best-effort relaying through connected app devices.

## 8. Limitations and safety
Android-only transport; connections depend on range, device compatibility, permissions, radio state and OS behaviour. Disconnected devices do not guarantee store-and-forward delivery. This prototype lacks production end-to-end encryption, strong identity verification, guaranteed delivery and certified emergency-service integration. It must not be used as the sole means of requesting rescue.

## 9. Future work
End-to-end encryption, verified identities, robust routing and acknowledgements, encrypted local database, offline map tiles, background relay, iOS transport, multilingual UI and field testing.

## 10. Conclusion
SmartMesh demonstrates how local peer-to-peer networking may supplement communication during internet or cellular outages and provides a foundation for further study of mobile networking and distributed systems.
