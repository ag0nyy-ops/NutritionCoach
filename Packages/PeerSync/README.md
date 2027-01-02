# PeerSync

Keeps an iPhone app and its Mac app in step over the home Wi-Fi. Built for the free Personal Team: no iCloud, no App Group, no
entitlement, so the Mac app signs with "Sign to Run Locally" and costs no App ID.

## How it works

- **Who talks to whom.** The iPhone app is the host. While it's open it advertises a Bonjour service (`_nutritionsync._tcp`,
  `_liquidsync._tcp`). The Mac app is the client: it watches for that service, connects, and runs every sync round.
- **When a round runs.** When the Mac connects, a few seconds after either app saves (the iPhone sends a `changed` poke), when you
  press Sync on the Mac, and once a minute while connected. Nothing syncs while the iPhone app is closed; it catches up next time
  it's open on the same Wi-Fi.
- **Security.** Every connection is TLS with a pre-shared key. Pairing: the iPhone shows a 6-digit code and opens a separate pairing
  service whose key comes from that code; the Mac types the code, and the iPhone sends it a random 32-byte key over that encrypted
  link. Every later connection uses the 32-byte key, so another device on the network fails the handshake and sees nothing. Pairing
  again makes a new key, which locks out any Mac paired before. The key is stored in the app's UserDefaults on both devices.
- **What syncs.** Each app turns its records into key -> canonical JSON (`SyncStore`). The Mac compares three key -> SHA-256 lists:
  its own, the iPhone's, and the one both agreed on after the last round (kept in Application Support/PeerSync on the Mac). So it
  knows who changed or deleted what since then. A record changed on one side goes to the other; a record changed on both sides
  differently goes to the iPhone's version, except that an edit always beats a delete. No schema changes and no timestamps needed.

## Using it

```swift
let sync = SyncCoordinator(role: .host, config: SyncConfig(app: "nutrition", serviceType: "_nutritionsync._tcp",
                                                          pairServiceType: "_nutritionpair._tcp"), store: myStore)
sync.start()          // host: on foreground; client: at launch
sync.stop()           // host: on background
sync.localChanged()   // after the app's ModelContext saved
sync.beginPairing()   // host: shows sync.pairingCode
sync.pair(code:)      // client
```

Both apps need `NSLocalNetworkUsageDescription` and `NSBonjourServices` (both service types) in Info.plist.

Copy this folder into each app as is, like HealthDesign. Tests: `swift test` (the merge rules and the message format).
