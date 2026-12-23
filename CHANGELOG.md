# Changelog

A version is two numbers, as 300.01, and yamabiko's is that of the tsubasa it
is built against. The first is the generation of the wire formats: releases
of one generation work together, and it moves, by ten, when both ends have to
be upgraded. The second counts the builds of that generation that went to the
release tests; the ones that passed are the releases, so their numbers rise
with gaps. As a Go module the same release is `v1.300.1`. Releases before
300.01 were numbered as [semantic versions](https://semver.org), the last of
them 1.0.0-rc.3.

What yamabiko and the server it connects to settle in the handshake is still
the tsubasa **wire protocol version** and what each can do;
`yamabiko -version` prints the release and that version both.

## 310.34 — 2026-12-23

A new panel, a first start that takes a link, and half the work for the
processor. It works with a server of any 310; for the speed, update both ends.

- **A download takes half the processor time or less**: between two ends on one
  core of a Xeon it went from 1200 to 2600 Mbit/s. On a processor without AVX2
  error correction is seven to nine times as fast.
- **A first start takes a link.** The panel asks for a server's link, or a
  subscription's address, and starts. The server prints the link with `-link`;
  `yamabiko -init` does the same without the panel.
- **The Windows archive has `wintun.dll`**: unpack it and open the panel.
- **The connections page says what each program is connected to, by which way
  and how fast**, and marks what could not be reached. A site is sent another
  way from its row.
- **The panel's tracks are by server**, drawn as a station's departure
  timetable, with what each track loses both ways.
- **Each server has a score**: from 100, a point goes for every 1 % the line
  lost in the last two minutes, every 15 ms of round trip, and every 1 % of the
  time nothing got through. The scorecard (`report`) has it too, and is in the
  log, where the panel says.
- **A name that goes the wrong way is put right where it is seen**, and a new
  rule holds at once, for names already looked up too.
- **One choice of disguise**: none, the obfuscation, or a visit to a site.
- **A server that does not answer no longer leaves the panel with nothing to
  do**: it says which one it waits for, and another can be chosen.
- **What was typed and not saved stays** after a look at another page.
- **On Windows it uses a quarter of the processor time it did when nothing is
  going on**, and opens a socket to a server in half a millisecond, not 70.
- **The iOS package can be installed with TrollStore as it is**, and has run on
  a phone, one and for a short while. (By wwalt1a, pull request 1.)
- **The proxy's address stays through a turn as an adapter**, and the gateway's
  switch through one as a proxy: a new key, `mode`, says which of the two
  yamabiko is. (Reported by flage256, issue 2.)
- **The log can be kept in a file** (`-log FILE`); the panel shows its last
  lines when yamabiko is gone.
- **The check of the nodes is right about nodes behind relays** (`via=`).
- The panel shows its version, its words are gone over in all three languages,
  and its icon stands on a plate of its own.

## 310.30 — 2026-12-22

This is 310.29 with a warning, and nothing else; it works with a server of
310.29.

- **yamabiko warns when TCP goes as packets and not as streams**, in three
  lines, red on a terminal and in `journalctl`, whatever `verbose` is: when it
  starts with an exit that takes no streams (a server without `-streams`),
  when it moves to one, and when `streams.tcp = false`. It says what to do
  about it. Before, a line was missing from the log and nothing else showed
  it; most of the speed on a path that loses comes from streams.
- **Getting started has a fourth step**: look in the log whether TCP goes as
  streams.

## 310.29 — 2026-12-22

yamabiko and the server it connects to have to be upgraded together: a build
numbered 310 or later and a server of 1.0.0-rc.3 or of a build numbered 300
or 301 make no session, and yamabiko's log says why (the wire protocol is
version 2). What changed is in tsubasa's changelog; for yamabiko it means
this:

- **The panel as a Mac application** (`Yamabiko.app`, for both processors,
  in `yamabiko-VERSION-macos-panel.zip`). yamabiko is inside it; the
  configuration is `~/Library/Application Support/yamabiko/yamabiko.toml`;
  **Start service** asks for an administrator's password through the
  system's own prompt. It is signed to run locally and no more (there is no
  developer identity behind it), so a Mac that downloaded it has to be told
  once to open it: see "On a Mac" in `gui/README.md`. Built on GitHub's
  Macs, where its tests run and it is started once; not yet used on a Mac
  by hand.
- **`transport = "faketcp-auto"` uses fake-TCP where fake-TCP is the
  faster, and UDP where it is not.** It went to fake-TCP when UDP lost much
  or answered nothing, and stayed. It now carries the session on fake-TCP
  for a few seconds when UDP has lost packets, counts what arrives, and
  stays only if that is clearly more (or as much, clearly sooner) and UDP,
  tried once more, delivers less again; and tries UDP the same way every
  ten minutes or so. A network that holds UDP to a rate and leaves TCP
  alone is found within half a minute of traffic; one that only loses
  packets, on either wire alike, keeps the session on UDP. The panel's
  Settings page names the choice "UDP, or fake-TCP where it is faster".
- **`reorder-hold` and `reorder-depth`** set how long a packet that has not
  come is waited for before those behind it pass (40 ms unless set), and how
  many are held behind it (256). Both are on the panel's Settings page. A
  packet behind a lost one now waits that long exactly; it waited up to
  twice as long on the server.
- **What yamabiko writes back as root stays the user's** (Linux, macOS,
  FreeBSD). The configuration saved from the panel, and the lists it
  downloads, were written as root's where yamabiko had been started with an
  administrator's rights: the panel, which is the user's, could then not
  read the configuration again, and the control socket, which goes to the
  configuration's owner, went to root.
- **An exit of several clients reaches this machine as soon as the tunnel is
  up.** yamabiko tells the exit the addresses of its adapter (`tun-addr`)
  when a session is made. Before, the exit learned them from the first
  packet sent from them: a machine that had sent nothing through the tunnel
  yet, or whose yamabiko had just been started again, could not be reached
  by the exit's other clients.
- **The chain's hops in the panel and in `/metrics` are asked for when they
  are looked at.** A relay no longer sends them every two seconds; the first
  look after a pause shows the hops as they were last told, and the next
  ones as they are.
- **An upload and a download at once both go at nearly full speed.** The
  one's traffic, coming the other way, made the round trips of the other's
  packets longer, which was taken for a path it had filled. On an emulated
  path of 100 Mbit/s each way, the two together: 167 Mbit/s with 1.0.0-rc.3,
  165 with 300.04, 178 now (the median of six runs each).
- **Downloads through the exit are a little faster, and wait less behind
  each other.** On an emulated path of 100 Mbit/s, 91.0 to 91.1 Mbit/s
  where 90.4 to 90.5 went, and 89.6 to 89.9 at 2 % loss where 89.1 to 89.3
  went, with a fraction of the queue at the bottleneck: what tsubasa's
  changelog calls the queue kept for the sender's own gaps, and the loss
  share that follows the path, not chance.
- **`cc.enabled` paces at the rate the path was measured to deliver.** With
  it on, a download the adapter's way read 15.9 to 16.4 Mbit/s where 78.8
  went without it; now 77.8 to 78.6, and what else is asked during it is
  answered sooner than with it off. Still experimental, and off by default.
  `cc.compete` is gone; a file that has it is still read.
- **A download behind a rate limit, or over a path that loses half its
  packets, is steadier.** Behind a limiter that lets bursts through, about a
  fifth of what the exit sent was for the burst and was dropped; it is a
  thirtieth, and what arrived waits a third less behind what did not when
  the path loses nothing else. On a path losing half and more at random,
  one download in eight started at a few Mbit/s of a hundred and stayed
  there; in 200 simulated starts none does at 50 or 60 % lost. tsubasa's
  changelog has the figures.
- **The panel's count of applications sent direct no longer has
  `direct_replies` and `direct_flows`** (`/v1/status`, under `apps`): they
  counted a translation table that was never in use.
- **An upload after a download begins at full speed.** After a large
  download, an upload on the same connection to the exit started near
  nothing and took about three seconds to reach the path's rate (a speed
  test's upload phase, a photo sent after a page loaded). Fixed in tsubasa's
  stream layer; 300.04 has it.
- **A server that stops answering is found out within a second, and a line
  that stops for a while keeps its session.** yamabiko gave a server up
  after five seconds without anything from it while it was sending, and
  when idle only after a keepalive had gone unanswered for fifteen. It now
  asks as soon as an answer it was owed is late, and gives the server up
  when more questions go unanswered than chance explains. With several
  addresses for an exit it goes to the next only when that one answers and
  the first does not. On an emulated path of 100 Mbit/s each way, the next
  address carried the traffic 0.8 s after the first stopped answering,
  where it took 5.5 s, and a download that lost the line for one second or
  three went on as before.
- **A download over a path that loses half its packets or more at random
  reaches the path's rate.** It used to stop at a small part of it: in
  simulation, over 40 Mbit/s losing three packets in five each way, twelve
  downloads of six seconds all came to 40 Mbit/s, where seven of twelve
  had stayed under 15.

- **An exit far away is reached.** With an exit that serves one client
  (`tsubasa-tun` without `-multi`), a handshake that took more than a
  quarter of a second left yamabiko unable to connect at all: it sent a
  second handshake, took the first answer, and the exit had already closed
  that session for the second. The fix is in the exit, which has to be
  upgraded with yamabiko.
- **The first page after connecting does not wait for seconds.** On an
  emulated line of 78 ms that loses 5 to 12 % of its packets and holds up
  the first of them, one connection in thirteen waited half a second to
  four for its first answer. None of 360 now waits for more than 0.4 s.
- **Downloads left paused, and connections an application never reads, no
  longer stop the others.** Four of them, each sent as much as it was let
  before it stopped being read, held all that yamabiko lets the exit send
  ahead of what is read, and nothing more came on any connection until one
  of them was read again. Now each takes a quarter of what is left at the
  most, however many there are. On an emulated path of 100 Mbit/s and
  160 ms, after four downloads paused one after another a fifth read 0 to
  1.3 MB in 10 s; now 114 MB, as fast as one alone.
- **`conn-window`** (the panel's "Connection window"; 32M unless set) is how
  far downloads may run ahead of what applications have read, all
  together; one has a quarter of it. Told to keep within a memory limit,
  as on a phone, yamabiko takes a quarter of the limit: 9 MB on the phone
  where it was 32.

- **The panel and yamabiko need no port.** `control = "unix:yamabiko.sock"`
  is a socket file beside the config, which only the config file's owner
  may use (on Windows, whoever may write in its folder); the example
  configs use it. The panel no longer asks at 127.0.0.1:9301 whatever the
  config says: it reads `control` from the config beside it (or the one
  `YAMABIKO_CONFIG` names), a socket file or an address and port, so a
  machine where something else has port 9301 can give yamabiko another
  one. A config that names an address and port goes on as it did. A socket
  file left by a run that was killed is replaced; a file there that is no
  socket, or one another yamabiko still answers at, stops the start and is
  said. Run on Windows 11, the panel's settings form over a real yamabiko
  through its socket, and on Linux, where the socket was given to the
  config file's owner.
- **The example configuration starts on macOS and FreeBSD.**
  `yamabiko.example.toml` had an address rule (`cidr,8.8.8.0/24,direct`), and
  such rules are refused at the start on those systems. On Windows and Linux
  it took the questions yamabiko asks of `8.8.8.8` through the tunnel out of
  it. A configuration copied from the example should lose the rule.
- **An array in the configuration may run over several lines**, each with a
  comment of its own. It had to be on one line, and `rules` with a rule to a
  line was refused.
- **`[apps]` with `enabled = false` is off.** Its lists were in force all the
  same as soon as `route.rules` had an address rule (`cidr`), and on a phone
  yamabiko did not start with them.
- **Error correction takes a tenth to a fifth less processor time** on a
  processor with AVX2 and no GFNI. The numbers are in tsubasa's changelog.

## 301.01 — 2026-12-21

yamabiko 301.01 and a server of 300.07, 300.05, 300.04 or 1.0.0-rc.3 work
together; nothing on the wire changed.

- **Error correction on a Mac with an Apple processor is about two and a
  half times as fast** where repairs are made three at a time, using the
  processor's matrix unit, and on any arm64 a little faster. The numbers
  are in tsubasa's changelog.
- **A stream packet's frames take no allocation** as it arrives or is
  rebuilt (by PatchouliTC).

## 300.07 — 2026-12-20

yamabiko 300.07 and a server of 300.05, 300.04 or 1.0.0-rc.3 work together;
nothing on the wire changed.

- **A connection to the exit no longer keeps the streams it has closed**
  when their last packets arrived behind one that was lost: what those
  packets carried was never taken as delivered, so the streams stayed for
  as long as the connection did. Fixed in tsubasa's stream layer; found by
  aborkun.
- **Error correction makes its repairs with less copying**, and on arm64 a
  little faster. The numbers are in tsubasa's changelog.

## 300.05 — 2026-12-20

yamabiko 300.05 and a server of 300.04 or 1.0.0-rc.3 work together;
nothing on the wire changed.

- **Error correction takes a third to a sixth of the processor time it did**
  on a processor with AVX-512 and GFNI, making repairs of what is sent and
  rebuilding what was lost of what arrives. The numbers are in tsubasa's
  changelog.

## 300.04 — 2026-12-20

### New

- **The country that is home, by its code** (`route.domestic = "jp"`; the
  panel's *Home country*). The networks kept off the tunnel were mainland
  China's, and so were the resolvers and the network the names desk went by.
  The key names any country, or `"none"`; left out it is `"cn"`, and
  `route.china-direct`, which it takes the place of, is still read (`true`
  is `"cn"`, `false` is `"none"`). Three things go by it:
  - the networks: a table of every country's is built in, from the five
    regional registries' delegations (239 countries, 180 509 networks, 567 kB
    in the program). It says who holds a network, not where its hosts are: a
    site served from a network registered elsewhere, as those behind the
    large content networks are, goes through the tunnel unless a rule or a
    probe says otherwise. For `"cn"` the table joins registrations that
    touch, 5515 routes where the list had 8795, and has the 18 networks
    registered to it at other registries than its own;
  - the resolvers for names that go direct (`names.domestic` left out): for
    `"cn"` the two there were, otherwise the machine's own network's,
    read from the system when yamabiko starts (two public ones, asked
    outside the tunnel, where they cannot be read);
  - the network a probe asks as for (`names.subnet` left out): for `"cn"` as
    it was, otherwise the start of the country's largest registration since
    2000, which is a carrier's in the countries looked at. With no country
    there is none, and nothing is probed. Asked from abroad as for ten
    countries' networks, four of each country's own sites: where a site
    answers by the asker's network the country's addresses came back (three
    of four for `cn`, as with the network picked by hand, and none of four
    with no network named), and elsewhere the answer was the same either way.

  A resolver that is asked through the tunnel (`dns`, `names.probe`,
  `apps.smart-dns`) is cut out of the country's networks: 8.8.8.8 is
  registered in the United States, and with that for home its questions
  would have left beside the tunnel. A config with `china-direct = false`
  now has the names desk go by no country: the machine's resolvers, and no
  probes unless `names.subnet` names a network.
- **A list may be named by its address.**
  `list,https://lists.example.org/ads.txt,block` is the rule it was, its
  value an address. yamabiko fetches the list once the tunnel is up, as any
  program on the machine would, keeps the copy beside the config (`fetched/`)
  and fetches it again when it is a day old, or at once when a config that
  names a new one is saved. `route.refresh` (the panel's *Lists*, under
  Routing) names another age, and `"0s"` fetches a list once. A start reads
  copies and waits for nothing; an address that does not answer, or answers
  with what is no list, leaves the copy it has and is asked again sooner (a
  minute later, then two, up to the hour); a copy no rule names any more is
  removed. Where the adapter is the system's, as on a phone, the list comes
  through the tunnel, its host's name asked of the adapter's resolver, and
  the copy is kept with the application's own files.
- **The networks in a list go the list's way.** Lists are read as they are
  published: `DOMAIN-KEYWORD` lines are keywords of the list's rule, and
  `IP-CIDR` lines, or ranges alone, are its networks. Those of a list that
  goes direct get routes outside the tunnel; those of a list that names a
  lane go by that lane; those of one that blocks have their packets dropped,
  as a closed lane's are (the application waits its connection out). The
  narrowest network that holds an address has it, and an address rule
  written out stands over a list's network of the same width. The routes
  are a set of their own beside the split routes, replaced as the lists
  change, journaled as those are so that a run that was killed leaves none
  behind, and a network that has a route already keeps it. A resolver that
  is asked through the tunnel is left out of a direct list's routes, as it
  is out of the home country's networks. IPv6 networks and
  lines of other kinds (programs, network numbers) are passed over with a
  count in the log. Run on Linux over a real path, where a list for a lane
  sent its addresses by the lane's exit and a blocked one's were not
  reached; and on FreeBSD 14.5, where a direct list's route was made, taken
  out at a stop, and removed by the next run after a kill. The routes on
  Windows and macOS are written as the split routes are and have not been
  run.
- **Resolvers over HTTPS.** An entry of `names.domestic` or `names.probe`
  written as an https address (`"https://223.5.5.5/dns-query"`) is asked as
  DNS over HTTPS, RFC 8484, and takes the way the entry beside it does: the
  domestic ones straight from this machine, outside the tunnel, so that the
  network you are on no longer reads those questions or answers them itself;
  a probe's through the tunnel. A domestic one may be at a name
  (`"https://dns.alidns.com/dns-query"`), which the machine's own network's
  resolvers are asked for; a probe's is written with an address, since its
  name could only be looked up outside the tunnel. The certificate is checked
  against the address or the name, and what is no answer to the question is
  refused.

  It is as quick as UDP because the connection is there before the question.
  It is opened when yamabiko starts and kept for three minutes after the
  last question; one the resolver closes meanwhile is opened again at once,
  resuming its session; one whose path has gone, as when the machine changes
  networks, is pinged, found out and dropped. Measured from a machine 7 ms
  from a public resolver that closes a connection after half a minute
  without a question (a ping does not keep it): 7.7 ms over UDP; over HTTPS
  7.0 ms on a kept connection, 7 to 10 ms for the first question after the
  start (35 to 80 ms with the connection made by the question), and 7 to
  8 ms after pauses of 45, 90 and 150 seconds (24 to 27 ms). Of three other
  public resolvers, one closed an idle connection within three minutes, and
  not within ten while pinged; one within five, pinged or not; one within
  ten, and not while pinged. A probe's resolver has its connection opened
  once the tunnel's routes are made: with the tunnel 150 ms there and back,
  the first name no rule names took 171 to 187 ms (167 to 195 ms over UDP,
  351 to 375 ms with the connection made by the probe).

  When yamabiko stops, the connections are ended before the tunnel's routes
  are taken out, each by a reset, which is sent once. A probe's resolver is
  reached through the tunnel, and a connection to it closed the usual way
  repeats its last packets until they are acknowledged: after the routes had
  gone, that was beside the tunnel. Stopped with such a connection open,
  eight times: no packet for the probes' resolvers left beside the tunnel,
  where one or two did each of six times before.
- **IPv6 through the tunnel** (`route.ipv6 = "tunnel"`, with the adapter's
  IPv6 address after its IPv4 one: `tun-addr = "10.9.0.2/24,fd09::2/64"`;
  the panel's *IPv6* has the third choice). IPv6 was refused, or left to the
  network. Carried, TCP to an IPv6 address goes as a stream the exit opens
  from its own IPv6 address, and UDP, ICMPv6 and TCP without streams go as
  packets through the exit's `-gateway`. What goes direct goes by IPv4: a
  name a rule sends direct, or a probe finds domestic, is told of no IPv6
  address, and a question for the IPv6 address of a name not sorted yet
  waits for the probe as the one for its IPv4 address does. A lane's names
  keep their lane over IPv6, an address rule may name a lane for an IPv6
  network, questions asked of a resolver over IPv6 are read by the names
  desk, and what the adapter says to its own link is kept out of the tunnel.
  Where the adapter is the system's it is given the address the config
  names. The gateway for the devices at home carries their IPv4, as before.
  Run on Linux, in namespaces with two exits and from a machine with no
  IPv6 through an exit on the real network (the README's *Limits* has what
  was asked of it), and on FreeBSD 14.5 as far as the exit; not run on
  Windows, macOS or a phone, nor with the proxy (`socks-listen`), whose
  inner stack is given the address too.

### Changed

- **Version numbers.** This release is 300.04, not 1.0.0: see the top of
  this file. A package that carried 1.0.0-rc.3 is upgraded by it.
- **The panel is built with Flutter 3.50.** Flutter has moved Material out
  of its framework into a package of its own, `material_ui`, and the panel
  and the trial application take it from there. Nothing on a page has
  changed. Building either takes Flutter 3.47 or later.
- **What is for the adapter's own network goes as packets**, whatever
  `streams.tcp` says. A stream is opened by the exit, so another client of
  the same exit (its `-client-to-client`) would see the exit's address where
  yamabiko's own belongs.

### Fixed

- **FreeBSD, macOS: a node reached over IPv6.** The route that keeps the
  node on the default gateway was written without the gateway's interface
  where the gateway is a link-local address, as an IPv6 one nearly always
  is. The system took it for the loopback's, yamabiko found its route
  missing and stopped, and the wrong route stayed in the table. Found and
  checked on FreeBSD 14.5; on macOS the route passed its test on a Mac
  (after the tag), and yamabiko over IPv6 has not run there.
- **An idle yamabiko comes back by itself when its exit is started again.**
  It made a new session only when it was sending and heard nothing; with no
  traffic it stayed on a session the exit no longer had. Its keepalive now
  asks, and one left unanswered for as long as keepalives are apart is taken
  to mean the session is gone. The exit must be one that answers keepalives
  (rc.3 or later).
- **Error correction on a processor with AVX2 and no AVX-512** (most of
  those sold before 2022, and many servers): each of its multiplications
  waited 60 to 100 ns on the processor, more than the multiplication took.
  Repairs are made and missing packets rebuilt 1.4 to 1.9 times as fast.
  Three more corrections to the tunnel's rate control come with the same
  tsubasa; its changelog has all four. (Found by aborkun.)

## 1.0.0-rc.3 — 2026-12-19

Built against tsubasa 1.0.0-rc.3: a session no longer opens with
datagrams of one length, and keepalives and calibration keep no fixed beat
(see tsubasa's changelog). A node reached over UDP or fake-TCP without
obfuscation is warned about when yamabiko starts or moves to it. Wire protocol
1, as before: a server of an earlier build still works, but TCP goes to it as
packets, not as streams, until it is of this build too, and yamabiko's log
says so (tsubasa's changelog, under *Changed*). From the same changes: with
`fec.enabled` a path that has lost nothing for long is sent repairs only
where they cost little, one to a hundred packets of a full stream and none
of a thin one (`fec.min` is 0 by default; a configuration that names it
keeps what it names); a
one-way stream is not taken for a dead path; and when the machine's network
changes yamabiko has its new session in a second or two, not after five of
silence.

### New

- **The line's upload speed, told to it** (`max-rate = "30M"`, or *Upload at
  most* in the panel's settings). What yamabiko sends as streams then never
  goes above it on the wire, IP and UDP headers counted; below it the rate
  is found as before. Downloads are the exit's: tsubasa-tun's `-max-rate`.
  Unset, nothing changes.

- **A node behind a chain of relays, with the session still its own**
  (`via=` in a node's link). A link may name a chain of relays
  (`tsubasa-middle`) in place of the server:
  `tsubasa://own-password@relay.example:15300?via=chain-password#Home`. Its
  address is the chain's first relay and `via` the chain's password; the
  session is with the server at the chain's end (an exit of this build, its
  `-carry-listen`), under the node's own password, which no relay has. The
  relays carry bytes they cannot read, the exit knows yamabiko by its own
  password, and TCP goes as streams end to end, where through relays alone
  it goes as packets; each hop repairs its own loss and has its own look.
  The adapter's MTU is 1343 where a node has `via` and `tun-mtu` is not set,
  at the default `mtu`; less with a smaller one.
  The panel keeps such a node's `via` and has no field for it: add the node
  as a link. tsubasa's changelog has what was measured, in an emulated
  chain and over a real one.
- **The flows that lose least, found each way.** Where an exit listens on a
  range of ports (`tsubasa-tun -listen :15300-15307`, an exit of this build),
  yamabiko keeps one flow more than it uses to a port drawn from the range,
  on trial, and each end moves its traffic to a flow that proves clearly
  better for its own direction: routers choose a flow's way by its ports,
  and choose again for the way back. Nothing is set in yamabiko; `paths`
  is then the most flows that carry traffic each way. What is found belongs
  to the session, so a hop or a reconnection looks again. tsubasa's changelog
  has what was measured.
- **`hop = "10m"`: a new session from fresh ports every so often.** At
  intervals drawn around the one given, yamabiko leaves its session to an
  exit for a new one made from new source ports, with a handshake of its own,
  the new one serving before the old is let go; connections under way go on
  across it. The panel's settings have the field. With an exit of this build
  nothing is lost at a hop, in the adapter's packets as in the streams: the
  exit keeps the old session until it hears yamabiko on the new one, and
  yamabiko tells it which session the new one takes the place of. An exit
  older than this loses, in adapter mode, what is sent in the two round trips
  a session takes to make. tsubasa's changelog has what was measured.
- **The QUIC look.** `look = "quic"` with `look-name`, in the obfuscation's
  place and over UDP: a session opens as a browser's HTTP/3 handshake to the
  named site and every packet after has the form of a QUIC packet. It needs a
  server of this build run with `-look quic -look-site`. A `tsubasa://` link
  carries it as `look=quic&sni=NAME`, each node has its own, the node check
  measures such a node by that handshake, and the panel's settings have both
  fields. tsubasa's changelog has what was measured and what the look does
  not do.
- **Fake-TCP on Windows** (`transport = "faketcp"`), through WinDivert:
  `WinDivert.dll` and `WinDivert64.sys` (from WinDivert's own release, 2.2.2)
  go beside `yamabiko.exe`, and yamabiko runs as administrator.
  `deploy/yamabiko-windows.md` has the steps. On one Windows 11 computer with
  Secure Boot on it carried 22 to 27 Mbit/s against UDP's 53 to 64 on the same
  path, which carried plain TCP at about 1: what held it was the path's way
  with TCP, not the client.
- **Fake-TCP with a look.** `look = "tls"` with `transport = "faketcp"`: the
  flow opens with Chrome's TLS ClientHello, its SYN carries a token the exit
  knows its clients by, and to anyone else the exit's port is closed or, with
  the exit's `-look-site`, is the site. yamabiko warns at start when a
  fake-TCP flow would open with bytes that look random (no look, and no
  `obfs.prefix = "tls"`).
- **A new session on a port that answers.** With an exit on a range of ports,
  yamabiko remembers them: when the port its session began on stops answering
  -- a censor blocks a judged flow's port for some minutes -- the next
  session goes to a port whose flow carries the traffic, or, after a
  handshake that is not answered, to the exit's next port. Over fake-TCP too,
  with an exit of this build on a range.

- **The board draws what each track carried, and each lane to its node.**
  With several paths, a track's row shows the datagrams it carried over the
  last two minutes, every track against one scale: which of them has the
  traffic can be seen, and since when. A lane's row is a line to the node it
  is set to: whole where the lane is there, in dashes where it waits for the
  node or is closed. A closed lane says how many packets it has refused.

- **The panel's settings are a form throughout.** The Settings page had
  the exits, the nodes, the lanes and the rules as lines of text to be
  written as the file writes them, and a dozen keys were not in it at all.
  It is now seven sections -- servers, routing, names, adapter or proxy,
  wire, loss repair, upkeep -- and every key of the file is a control of its
  kind: a switch, a choice, a number, a length of time with its unit, a list
  to add to and take from, rows for an exit's name and address, a lane and
  its server, a range and where it goes. A server is its fields in a dialog
  (name, address, password, transport, obfuscation or look), and a link
  pasted in becomes one; a server that is not changed keeps its link as it
  was written, so that a subscription still knows its own. Keys the form
  did not have before: the adapter's resolvers, IPv6, the names desk's
  resolvers, network and time to keep answers, streams, the gateway, the
  proxy's networks and devices without keys, the loss left after repair and
  the request for more, the log's detail. The password can be set there,
  and is never sent to the panel. What the file leaves out is shown as what
  yamabiko takes in its place, and stays left out until it is changed. A
  form that could not be read cannot be saved over the file.

### Fixed

- **Streams after the exit restarts.** yamabiko kept its stream connection
  across a new session to the same exit, which a restarted exit no longer
  had: every connection through it failed for as long as the exit went on
  answering. Both ends now see it and start afresh; between two network
  namespaces requests were answered again 6 s after a restart, where none was
  in the 150 s after.
- **A fake-TCP rule left behind on Linux.** yamabiko ended before its
  fake-TCP wire had closed and taken its firewall rule away; it now waits for
  its wires, two seconds at most.
- **A reset from the path no longer ends a fake-TCP flow** unless it is at the
  very byte expected next, as RFC 5961 has real stacks do.

### After the tag

The archives and the iOS package were built again from a commit after the
tag, with tsubasa's fix below.

- **Fixed: speed tests no longer stall every connection after them.** A
  stream reset with data still on its way to yamabiko kept that data counted
  against the connection's window: a speed test, which drops its connections
  when it is done, wore the window away, and then nothing came on any
  stream until the session was made again. All that arrives of a reset
  stream is now taken as read (tsubasa's changelog has the measurements).
- **An example of routing by lanes**, `deploy/yamabiko-lanes.toml.example`.

## 1.0.0-rc.2.5 — 2026-12-16

The last package before rc.3. It needs tsubasa 1.0.0-rc.2.5 to build; a
server of any release candidate works with it.

### New

- **Lanes: more than one exit at a time.** A lane is a name for a choice of
  exit. `[lanes]` sets each to one of the nodes, and a rule of `route.rules`
  that ends in a lane's name, where it could say `proxy`, sends what it rules
  through the tunnel by that node: `suffix,example.org,work`,
  `list,work.txt,work`, `cidr,203.0.113.0/24,work`. Everything else goes by
  the node in use, as before. A lane's node runs beside the one in use on a
  session of its own, and one that carries nothing sends keepalives only. A
  name's lane is decided at its DNS question, which goes by the lane's node
  too, so that the name resolves as it does from there; no address is made
  up. While a lane's node does not answer, the lane's connections are refused
  and go by no other node. `POST /switch?exit=NODE&lane=LANE` sets a lane to
  another node without a restart, the connections under way finishing where
  they are; `/status` lists the lanes; the panel shows them on the board,
  offers them in a rule's choice and has them in the form. Lanes need `nodes`
  and the adapter.
- **iOS, a preview.** `mobile/` has the proxy mode as a framework for iOS
  and a trial application around it: a configuration, Start and Stop, a
  fetch through the proxy with its time and rate, the log, and a report to
  paste into an issue, with the password, the keys and every address left
  out. It is a proxy on the phone itself, not a VPN: what is pointed at it
  goes through the tunnel, the rest does not. The release carried the
  application unsigned until the package of *Added after the tag* took its
  place; `mobile/README.md` says how to put it on a phone, what has been
  checked and what has not.

### Fixed

- **An idle client kept a processor busy** where the server takes streams:
  see tsubasa's changelog. An idle rc.2.1 client on a machine of two
  processors took 40 s of processor time in 30 s; this one takes 0.03 s.
- The other repairs to streams in tsubasa 1.0.0-rc.2.5 are yamabiko's as
  well: it sends its uploads through the same code.

### Changed

- **A warning at start** for a UDP or fake-TCP node used without `obfs`.

### Added after the tag

- **macOS.** The adapter mode runs on macOS (tsubasa's new adapter there: a
  utun, FreeBSD's routes, resolvers set with `networksetup`), tested on a
  Mac end to end against an exit on the same machine; the README's limits
  say what was run and what was not. The release's macOS archives are
  built from the commit that has it. `go install` of the tag
  `v1.0.0-rc.2.5` builds the proxy mode alone on a Mac.
- **iOS as a VPN: written and compiled, not run.** `mobile/vpn` is yamabiko
  as the system's VPN service on iOS, an application and its packet tunnel
  extension, so that every application's traffic goes through the tunnel
  and goes on when the application is not in front. Under it is the adapter
  mode over an adapter the system owns (`yamabiko.RunTunnel`): the same
  tunnel, names, streams and lanes, with no call that changes the system.
  What a desktop does with routes is done per packet: the system is asked
  to keep the direct networks outside the adapter, and what arrives for one
  all the same is sent out by the client itself (`route.split = "client"`
  takes everything in from the start). The core is tested on a desktop, and
  the build compiles the application and its extension. **Nothing has run
  on a phone**, and signing it needs membership of the Apple Developer
  Program: a free Apple ID is not given the capability. The release page
  carries it unsigned (`yamabiko-vpn-unsigned.ipa`) in place of the trial
  application's package, which is no longer offered there: a proxy inside
  one application was of no use to the others on the phone. Its source
  stays in `mobile/trial`, where the build runs it in a simulator.
  `mobile/vpn/README.md` says what is checked and what is not.

### Fixed after the tag

- **The panel's Start button did nothing on Windows** where yamabiko needs
  administrator rights, which is the adapter mode. The panel asks for the
  rights through PowerShell and started it detached; a PowerShell with no
  console runs nothing and ends as if all were well, so no prompt came and
  yamabiko was not started. It is now started with a console that is not
  shown, and a start that is refused or fails is said in the panel. The
  release's Windows archive has been replaced by one whose panel has the
  fix, beside the `yamabiko.exe` of the tag; the release page says which
  archive is which. Run in testing: PowerShell as the panel starts it, and
  the panel's command without its request for rights. The system's prompt
  for rights was answered by no one there. The Windows archives of rc.2
  and rc.2.1 keep the fault: with them, start `yamabiko.exe` from a
  terminal opened as Administrator, and the panel finds it.

## 1.0.0-rc.2.1 — 2026-12-15

rc.2 built against tsubasa 1.0.0-rc.2.1, whose streams no longer stand still
on a path losing a fifth of its packets (see tsubasa's changelog): yamabiko
sends uploads through the same code. Nothing else changes; a server of any
release candidate works with it.

## 1.0.0-rc.2 — 2026-12-14

The second release candidate. It needs tsubasa 1.0.0-rc.2 to build; a server
of either release candidate works with it.

### New

- **TCP as streams.** Where the server runs with `-streams`, a TCP
  connection ends in yamabiko and the server opens it again, with one layer
  retransmitting instead of two; see tsubasa's changelog. `streams.tcp =
  false` keeps TCP in packets. UDP stays in packets, where the tunnel's loss
  recovery protects it; `streams.udp = true` sends it as datagrams on the
  stream connection instead, which lost more when measured.
- **Moves without a restart.** With the adapter, moving to another exit or
  node reaches the new one beside the one in use and moves once it answers.
  New connections use the new one; those under way finish where they began.
  Nodes, each with its own password and transport, no longer take a restart.
  `/switch` answers with what moved, and `/status` lists what is finishing.
- **The proxy for the devices at home.** With `socks-listen` on an address
  the local network reaches, the proxy serves the private networks the
  machine is on and nothing else. A device can be given a key (`yamabiko
  -new-key NAME`, or the panel's Devices page, which shows it as a QR code);
  keys are made and revoked while it runs (`/socks/keys`, `/socks/qr`).
  SOCKS5 carries UDP too (UDP ASSOCIATE).
- **The gateway of a home network** (Linux, `gateway.enabled`): devices that
  take the machine as their gateway are carried as its own traffic is, their
  DNS sorted name by name.
- **DNS answers are kept** and given again while they are renewed
  (`names.serve-stale`), so that a name asked often is answered at once.
- **An exit at an IPv6 address.**
- **The panel** speaks English, Chinese and Japanese, has a Devices page,
  shows a move as a change of trains, and is its own title bar. The Windows
  archive carries the panel beside yamabiko.
- **FreeBSD:** the adapter and the proxy, without routing by application,
  the gateway or the panel. README's *Limits* says what was tried there.
- **Packages:** manifests for winget, Chocolatey and Nixpkgs in
  `packaging/`.

### Fixed

- **Windows: direct traffic and new sessions went through the tunnel** on a
  machine where a disconnected adapter still had a default route (Wi-Fi
  switched off beside a cable, for one). The routes that keep direct
  addresses and the servers off the tunnel were made on that adapter and had
  no effect, so addresses meant to go direct went through the tunnel, and a
  reconnect or a move opened its session inside the tunnel. The gateway is
  now chosen among connected adapters, by metrics read rightly, and
  yamabiko's own sockets are bound to the way out besides; a move whose
  socket would still leave by the adapter is refused, in words.

## 1.0.0-rc.1 — 2026-12-12

The first release candidate, and the first under this name in a repository of
its own: until now yamabiko was developed inside tsubasa's.

It is released under the PolyForm Noncommercial License 1.0.0: free to use,
change and pass on for any noncommercial purpose; commercial use needs a
licence from the author (see the README).

### What 1.x promises

- **Config keys** keep their names and meaning. New ones may be added.
- **The control address's endpoints** (`/status`, `/switch`, `/config`,
  `/connections`, `/nodes`, `/subscription`, `/logs`, `/quit`) keep their
  paths and the fields they return. New fields may be added.
- **Not covered:** anything marked experimental below.

### What is in it

- A client for tsubasa tunnels on Windows and Linux: a network adapter that
  carries all traffic, or a local SOCKS5 / HTTP-CONNECT proxy that needs no
  privileges.
- Split routing by destination (domestic addresses direct, the rest
  tunnelled; your own ranges and rules) and by application.
- Several servers, switched without taking the adapter down, and left by
  themselves when the one in use goes silent.
- A subscription: a URL that serves a list of servers, remembered and
  fetched again on request.
- Names sorted at the DNS question: rules by name, suffix, keyword or list
  file, and names no rule names sorted by asking, through the tunnel, what a
  client on a domestic network would be told, a whole site at a time. Real answers only,
  and a route for a single address where its name is to go the other way.
  What the probes found is kept across restarts, encrypted for the user.
- Every transport tsubasa has: UDP, UDP over several paths at once, a TLS
  stream, UDP under a TCP header (Linux).
- A local control address and a desktop panel over it: every server's
  condition, the session's paths, traffic, the log, the settings, and
  starting, stopping and restarting yamabiko.

### Experimental

- **The `direct` group of per-application routing.** See README's limits.
- **`cc.enabled`, congestion control.** tsubasa's; off by default.

### Known limitations

README's *Limits* section is the full list. The one a first user meets: the
tunnel carries IPv4, and IPv6 is refused while it is up so that applications
fall back; on Windows a TCP connection learns of the refusal after about two
seconds and a UDP application is not told at all.
