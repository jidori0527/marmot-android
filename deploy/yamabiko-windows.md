# yamabiko on Windows

yamabiko runs on Windows using **Wintun** (WireGuard's TUN driver). tsubasa adds
no new Go dependency for this — it calls `wintun.dll` directly through
`golang.org/x/sys/windows` — but the DLL has to be beside it. The release
archive has it, so there steps 1 and 2 are done.

## Setup

1. **Build** (from a checkout, any OS):

   ```sh
   GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build ./cmd/yamabiko
   ```

2. **Get wintun.dll**: download the official zip from <https://www.wintun.net>,
   and copy `bin\amd64\wintun.dll` to **next to `yamabiko.exe`**: yamabiko loads
   it from there by full path and from nowhere else (it runs elevated, and a
   DLL of that name anywhere else is not to be trusted). Use the build matching
   your CPU (amd64 / arm64). The DLL is signed by WireGuard LLC; check with
   `Get-AuthenticodeSignature wintun.dll`.

3. **Write the config** (e.g. `yamabiko.toml` next to the exe, or pass `-config`):
   see `deploy/yamabiko.toml.example`. `tun` becomes the Wintun adapter name.

4. **Run as Administrator** (creating the adapter and editing routes needs it):

   ```bat
   set TSUBASA_PASSWORD=your-long-secret
   yamabiko.exe -config yamabiko.toml -v
   ```

   yamabiko creates the Wintun adapter, assigns its address via `netsh`, and
   installs the split tunnel: domestic addresses stay on your normal
   connection, everything else goes through the tunnel. Existing on-link routes (your LAN, the adapter
   subnet) are left alone. On exit it removes the adapter and its routes.

## Notes

- **Routing.** Besides the split by address, yamabiko routes by application
  (`[apps]`) and by name (rules in `route.rules`, and names sorted at the DNS
  question; see the README).
- **Routes go in through the IP Helper API.** The ~8800 prefixes of the
  built-in list are added, and on exit removed, by direct calls rather than `netsh`: a tenth of
  a second to add them where `netsh` took seven. They are in
  the active store: a reboot clears them, whatever happened to the process.
- **Other VPNs.** The "physical" gateway yamabiko keeps direct traffic and its
  own server on is the default route of a hardware interface when there is one,
  so another VPN's adapter is not mistaken for it. Running two tunnels that
  both want the default route is still not something to do.
- **fake-TCP (`transport = "faketcp"` / `"faketcp-auto"`) needs WinDivert.**
  Windows has no way for a program to send TCP segments of its own making and
  keep the system's TCP from answering the server's; WinDivert's driver does
  both. Download the official release (2.2.2,
  <https://github.com/basil00/WinDivert/releases>) and copy
  `x64\WinDivert.dll` and `x64\WinDivert64.sys` next to `yamabiko.exe`:
  yamabiko loads the DLL from there by full path and from nowhere else. The DLL
  installs the driver the first time it is used, so yamabiko must run as
  administrator (TUN mode does already). The driver is signed (check with
  `Get-AuthenticodeSignature WinDivert64.sys`); the DLL is not. The driver
  takes only the segments of the one flow (the server's address and both
  ports), and the system routes ours by their destination, so the route to
  the server must leave by a physical adapter: TUN mode pins it there; with
  another VPN's adapter holding the default route, the segments go into that
  VPN instead. Windows dials only: the server runs on Linux.
- **iOS** isn't covered by this CLI (it needs a Network Extension app).
- **Gateway/server mode is Linux-only.** Run the tsubasa server (and any
  `-gateway`) on a Linux box; yamabiko on Windows is the client.
