# yamabiko as a VPN on iOS

**State: run on one phone, for a short while.** On 2026-12-23 a contributor
installed the package of 310.29 with TrollStore, its entitlements put in as
below, and the tunnel carried traffic: their exit saw the session, some
eleven connections, and about 49 Mbit/s down over five seconds. Memory over
time, sleep and wake, a change of network and the battery are unchecked. The
Go side is tested on a desktop (below); the Swift side is compiled and linked
by the continuous build, the only Mac it has met. A simulator has no VPN
services to run it with.

The trial beside it (`../trial`) runs the proxy inside one application and
carries that application's own fetches. This is the other thing: the
system's VPN service, so that every application's traffic goes through the
tunnel and goes on when the application is not in front.

## What it is made of

- **The core** is yamabiko's own, the code the command runs with an adapter:
  `yamabiko.RunTunnel` (`internal/yamabiko/tunnel.go`) behind package
  `mobile`'s `StartTunnel`, `InputPacket`, `StopTunnel`, `TunnelControl`,
  `DeriveKeys`, `PrimeKeys` and `SetMemoryLimit`, bound with gomobile.
  On a phone the adapter is the system's: the core is handed each packet,
  hands back the packets for the adapter, and says once what address, routes
  and resolvers the adapter is to have. It changes nothing of the system.
- **`Tunnel/`** is the packet tunnel extension, a `NEPacketTunnelProvider`:
  it gives the adapter what the core asks for, reads the adapter into the
  core and writes the core's packets to it.
- **`App/`** is the application, one screen in SwiftUI (English and
  Chinese): the configuration, the switch, the exit in use and the lanes with
  a choice for each, the log.
- **`project.yml`** describes the Xcode project for XcodeGen. No project file
  is kept, and no team or signing identity is named anywhere.

## What the core does differently on a phone

A desktop yamabiko keeps the direct networks outside the tunnel with routes
of the system and moves single addresses with routes too. Here:

- The system is asked to keep the direct networks outside the adapter (the
  extension gives them as excluded routes; the built-in list is some
  thousands of them). If the system refuses a list that long, the extension
  gives the servers alone. A packet for a direct network that reaches the
  core all the same is sent out by the core: a userspace stack ends the
  connection and opens it again on a socket of the extension's, which the
  system keeps outside its own adapter. `route.split = "client"` asks for
  that from the start, with no list given to the system.
- A single address the names desk sends the other way than its network is
  looked up for each packet. Towards the tunnel that works only where the
  packet arrives: with the system keeping a network outside, a name ruled
  `proxy` or into a lane that resolves into that network goes outside, and
  the core's log says so once.
- The probes that sort names no rule names are asked from a stack of the
  core's inside the tunnel, since the extension's own sockets go outside.
- Deriving a key from a password takes 64 MiB, more than an extension may
  use. The application derives the keys and hands them to the extension in
  the VPN configuration.
- The control plane listens on no port. The application asks its extension
  through provider messages, which reach nobody else.

Lanes, streams, the names desk with its rules and probes, nodes and exits,
moves without a restart: as with the command. Not here: rules by application
(`[apps]`), the gateway, the proxy for other devices, the transports under
TCP headers, and what `control` and `metrics` listen on.

## What has been checked, and what has not

On a desktop, with no phone and no Mac:

    go test ./internal/yamabiko -run 'RunTunnel|SingleAddresses|ProbesAreAsked|PrimedKeys'
    go test ./mobile -run TunnelStartUseStop

The first runs the core over an adapter a test plays, against an exit in the
test: a page through the tunnel, a page of a direct network sent out from
the core, a blocked name answered at once, IPv6 refused, a probe asked from
inside the tunnel with its answer back at the desk, the control plane asked
without a port. `-run RunTunnelCarriesIPv6` is the same with IPv6 carried
(`route.ipv6 = "tunnel"`): the adapter told its IPv6 address, a page over
IPv6. The extension's part of that, giving the adapter the address, is in
the Swift, which the continuous build compiled and linked with 300.04; it
has not run. The second makes the calls the extension makes, in its
order. `GOOS=ios go build ./mobile ./internal/yamabiko` passes, and the
Swift is written against the header gobind generates from package `mobile`.

The continuous build (the `mac` workflow) compiles the application and the
extension for a phone without signing them, and keeps the result as
`yamabiko-vpn-unsigned.ipa`. That shows the Swift compiles and links against
the framework, and nothing more.

Not checked by anyone:

- on a device beyond the short run above: the excluded routes being taken,
  memory under the system's allowance over time, sleep and wake, a change of
  network, battery;
- memory above all. Developers report that the system stops a packet tunnel
  extension at about 50 MB. The Go runtime is told to keep within 36 MB
  (`Shared.memoryLimitMB`), a guess, and what the exit may send ahead of
  what the applications have read is held to a quarter of that
  (`conn-window` sets it).

## Building

It needs macOS with Xcode, XcodeGen, Go, and membership of the Apple
Developer Program: the Network Extensions capability is not given to a free
Apple ID, so a build signed with one does not install.

    # the Go core, at the root of the repository
    go install golang.org/x/mobile/cmd/gomobile@latest
    go install golang.org/x/mobile/cmd/gobind@latest
    go get golang.org/x/mobile/bind@latest
    gomobile init
    gomobile bind -target=ios -iosversion=15.0 -o Yamabiko.xcframework ./mobile
    git checkout -- go.mod go.sum

    mkdir -p mobile/vpn/Frameworks
    cp -R Yamabiko.xcframework mobile/vpn/Frameworks/
    cd mobile/vpn
    xcodegen generate
    open YamabikoVPN.xcodeproj

In Xcode, set your team on both targets, and bundle identifiers of your own:
the extension's must be the application's with `.tunnel` after it. Both
targets carry the Network Extensions entitlement with
`packet-tunnel-provider`.

To compile without signing, as the continuous build does:

    xcodebuild -project YamabikoVPN.xcodeproj -scheme YamabikoVPN \
      -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO build

The unsigned package from that build is on the release page
(`yamabiko-vpn-unsigned.ipa`). It is for the holder of a membership to
sign: with identifiers of their own on the application and its extension,
and a profile for each that carries the Network Extensions entitlement.

[TrollStore](https://github.com/opa334/TrollStore), on the versions of iOS it
supports (of those yamabiko runs on: 16.0 to 16.6.1, 16.7 RC and 17.0),
installs the package as it is, from 310.34 on. It keeps the entitlements a
binary carries, and one built with signing off carries none, so that with
the packages before the system refused to make the VPN. The build puts them
in before it packs:

    ldid -SApp/App.entitlements Payload/YamabikoVPN.app/YamabikoVPN
    ldid -STunnel/Tunnel.entitlements \
      Payload/YamabikoVPN.app/PlugIns/YamabikoTunnel.appex/YamabikoTunnel

Any other phone does not install it unsigned. A developer identity's
signature replaces these.

## The configuration

yamabiko's own TOML for the adapter mode, pasted into the application:

    nodes  = ["tsubasa://PASSWORD@192.0.2.1:15300?obfs=tls#first", "tsubasa://PASSWORD@192.0.2.2:15300?obfs=tls#second"]
    active = "first"
    tun-addr = "10.9.0.2/24"

    [fec]
    enabled = true

    [lanes]
    work = "second"

    [route]
    rules = ["suffix,example.org,work"]

`tun-addr` is the address the system's adapter is given. The configuration,
password and all, is kept in the application's own files and in the VPN
configuration the system keeps for it.
