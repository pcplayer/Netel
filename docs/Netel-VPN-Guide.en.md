# Netel VPN Guide

[简体中文](Netel%20VPN%20使用指南.md) · [Netel user guide](Netel-User-Guide.en.md)

Menu paths in this guide include the Chinese labels shown by the application.

## Access an Office LAN from a Remote Computer

Suppose office computer **B** has a physical network adapter at `192.168.1.164`. You want remote computer **A** to reach office computer **C**, for example at `192.168.1.100`. B forwards traffic. C can keep its existing gateway and does not need Netel.

**Keep B's physical address and set its virtual address to `10.253.244.2`. Reserve `192.168.1.167` on the office LAN for A.** This version requires B's virtual address to be outside the office subnet, so an address such as `192.168.1.165` is unsuitable for B's virtual adapter.

Update both `Netel.exe` and `NetelV.exe` on A and B. Older NetelV builds cannot read the new Netel launch parameters. Access in a real three-computer setup and network recovery after disconnecting still need field testing.

### 1. Check Address Availability

- Run `ipconfig` on B and identify the Ethernet or Wi-Fi adapter with address `192.168.1.164`. Use `/24` in the example only if that adapter has subnet mask `255.255.255.0`. For another mask, confirm the prefix length with your network administrator.
- Have the network administrator reserve `192.168.1.167` for A, verify that no other device uses it, and exclude it from the DHCP pool. An unanswered ping does not establish that an address is free.
- A can keep an existing OpenVPN or Wi-Fi address of `192.168.1.137/24` while using `192.168.1.167` for NetelV. An overlapping subnet does not block the tunnel if neither virtual address is in use. NetelV installs a higher-metric subnet route, so Windows generally prefers the existing connection to that subnet. If both networks use the same destination IP, the address alone cannot distinguish them.

### 2. Configure Both Computers

**Local** always refers to the computer you are configuring. Enter IPv4 addresses without a prefix in Netel. NetelV fills in **Reserved address for A** (A 预留地址) when it receives a tunnel start request. The field stays blank while waiting.

| App and setting | Office computer B (proxy) | Remote computer A (client) |
|---|---|---|
| Windows physical adapter | Keep `192.168.1.164` | Keep the existing settings |
| NetelV → VPN mode (VPN 模式) | B proxies LAN (B 代理局域网, Proxy ARP) | A accesses LAN (A 访问局域网) |
| NetelV → Reserved address for A (A 预留地址, read-only) | Reads the remote virtual IP `192.168.1.167` | Reads the local virtual IP `192.168.1.167` |
| NetelV → Prefix (前缀) | `24` | `24` |
| NetelV → UDP listen port (UDP 监听端口) | `42860` | `42860` |
| Netel → Local virtual IPv4 (本机虚拟 IPv4) | `10.253.244.2` | `192.168.1.167` |
| Netel → Remote virtual IPv4 (对方虚拟 IPv4) | `192.168.1.167` | `10.253.244.2` |
| Netel → Local NetelV listen port (本机 NetelV 监听端口) | `42860` | `42860` |

1. Run `NetelV.exe` as administrator on both computers. Make sure the appropriate `wintun.dll` is next to it. If NetelV is already listening, disconnect the VPN first, then select **Stop listening** (停止监听).
2. Select the mode, verify the prefix and port, then select **Start listening** (启动监听). Confirm that the app displays `127.0.0.1:42860`. Netel and NetelV must use the same port on each computer. A and B can use different ports.
3. On each computer, run Netel under your usual Windows account. In **Contacts** (联系人), right-click the other peer and choose **VPN → VPN settings** (VPN → VPN 参数设置). Enter the values from the table and select **Save settings** (保存参数).

### 3. Grant Access and Connect

To let remote computer A initiate the tunnel, open **Settings → VPN access permissions** (设置 → VPN 访问权限) in Netel on B. Add A and enable **Allow automatic access** (允许自动接入). Proxy mode provides access to other hosts on the subnet. Grant it only to trusted contacts.

Once both copies of Netel are online with an authenticated P2P connection, right-click B under **Contacts** on A and select **VPN → Connect VPN** (VPN → 建立 VPN). B does not need to initiate a second connection. If B should also be able to initiate the tunnel, grant B access separately on A. The A and B modes in the table stay the same whichever side initiates the connection.

### 4. Verify Access to the Third Computer

Run these commands in Command Prompt on A. Replace the second address with an online office device.

~~~bat
ping 10.253.244.2
ping 192.168.1.100
~~~

The first command tests the tunnel to B. The second tests LAN access to C. Pinging A's own `192.168.1.167` tells you nothing about the tunnel. If OpenVPN is also connected, Windows might still route gateway traffic through it. Run `Find-NetRoute -RemoteIPAddress 192.168.1.1` in PowerShell on A to check the outgoing interface. To test Netel alone, disconnect OpenVPN, verify that the route to the gateway uses NetelV, and run `ping 192.168.1.1`. If C blocks ping, connect to a service that C exposes. For Windows file sharing, for example, enter `\\192.168.1.100\share-name` in File Explorer on A and substitute the actual share name.

To verify the proxy reply, run `arp -a` on C after C has communicated with A. The MAC address for `192.168.1.167` should match B's physical adapter address as shown by `ipconfig /all` on B.

### 5. Troubleshooting and Disconnecting

| Symptom | What to check |
|---|---|
| No acknowledgment arrived, so VPN invitation delivery is unconfirmed | With current versions of Netel on both sides, correlate the same `tunnel` and `attempt` in the logs. Check `offer_queued` and `rpc_forwarded` on A, then `rpc_received`, `offer_received`, and `offer_ack_queued` on B, and finally `offer_ack_received` on A. `rpc_forwarded` means the RPC was passed to the lower layer. `rpc_expired` indicates local queue expiry, and `rpc_proof_changed` indicates a change in authentication generation. Either the invitation or acknowledgment can be interrupted. |
| The peer received the invitation, but the wait for readiness timed out | B accepted the request. Check NetelV status and `local_ready` on B first. If B logged `ready_queued`, look for `ready_received` on A. |
| Local NetelV is not listening | Select **Start listening** in the local NetelV and check that both apps use the same local port. |
| Another device responds to ARP for the reserved address | Ask the administrator for another unused address. Update A's local virtual IPv4 and B's remote virtual IPv4 in Netel. |
| Route conflict | Compare the reported address, prefix, and interface index with `route print -4`. NetelV rejects either virtual IP if it already has a dedicated `/32` route. Avoid deleting system routes to resolve the conflict. |
| B cannot find a matching interface | Check B's active adapter address and subnet mask, and verify the prefix for the reserved address. |
| B's virtual IP responds, but C is unreachable | Confirm that B shows **Proxy ARP enabled** (Proxy ARP 已启用) and that both ends use the same reserved address and prefix. Try reaching C from B directly, then check C's service, access permissions, and firewall. |

On either end, right-click the contact and select **VPN → Disconnect VPN** (VPN → 断开 VPN). A normal disconnect removes the proxy and routes for the tunnel and restores the forwarding settings it changed. To prevent future access, remove the contact's permission under **VPN access permissions**. Disconnecting alone leaves the grant in place.

**NetelV returns to point-to-point mode after restart.** Before accessing the LAN again, select the mode, check the prefix, and start listening on both sides. Keep Netel and NetelV running while connected.
