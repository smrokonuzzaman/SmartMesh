# SmartMesh Test Plan

Test with at least two physical Android phones; emulator-only testing is insufficient for Nearby Connections.

| ID | Test | Expected result |
|---|---|---|
| T01 | Launch app | Dashboard opens without internet |
| T02 | Deny nearby permissions | App reports permissions are missing |
| T03 | Start mesh on two phones | Devices can discover and connect |
| T04 | Send CHAT | Receiver stores it in History |
| T05 | Send SOS | Confirmation appears; alert sent to connected peers |
| T06 | Send BROADCAST | Connected peers receive the message |
| T07 | Share location | Permission is requested and coordinates sent |
| T08 | Receive duplicate ID | Duplicate is ignored |
| T09 | Stop mesh | Discovery and endpoints stop |
| T10 | Move out of range | Connection may drop; no false delivery claim |

Never test by contacting real emergency services. Clearly label demonstration messages as tests.
