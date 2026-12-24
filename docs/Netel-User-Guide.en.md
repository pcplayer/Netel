# Netel User Guide

[简体中文](Netel%20使用手册.md) · [Project home](../README.md) · [Netel VPN guide](Netel-VPN-Guide.en.md) · [Build from source](BUILD.en.md)

This guide covers Netel and NetelV for Windows x64. Netel supports chat, file transfer, file sharing, blogs, voice, and remote assistance. NetelV provides optional virtual network adapter and VPN features. Where helpful, menu paths include the labels shown in the Chinese interface.

## 1. About Netel

Netel is a peer-to-peer communication app for Windows. Two computers can discover each other on the same LAN or exchange addresses through a discovery service you host. Once connected, users can chat, transfer files, and collaborate. If a direct connection is unavailable, peers can use the UDP relay you enable on the discovery node.

## 2. Installation and Upgrades

### 2.1 Minimum Runtime Layout

For chat, file transfer, and the discovery service, put the executable and the Firebird runtime in the same directory, writable by your current Windows user.

~~~text
D:\Netel\
  Netel.exe
  Firebird-x64\
    fbclient.dll
    plugins\
      engine13.dll
    ... remaining Firebird runtime files and subdirectories
~~~

Use `Netel.exe` from a trusted Win64 release or build it yourself. `Firebird-x64` is the Firebird 5 embedded runtime for Windows x64. If it did not come with Netel, get the **Windows x64 ZIP** from the [official Firebird 5 downloads](https://firebirdsql.org/en/firebird-5-0/). Extract or copy the entire directory that contains both `fbclient.dll` and `plugins` next to `Netel.exe`, and name it `Firebird-x64`. Retain the message files, configuration, licenses, other dependencies, and original subdirectories. The embedded engine runs inside the Netel process.

Add these optional files only for the features you use.

| Feature | Required files |
| --- | --- |
| Real-time voice and voice messages | Win64 `opus.dll` next to `Netel.exe`. |
| Audio processing such as acoustic echo cancellation | Optional `NetelAudio.dll` and its runtime dependencies next to `Netel.exe`. |
| VPN between contacts | `NetelV.exe` and the official signed AMD64 `wintun.dll` in the same directory. Run NetelV as administrator when using the VPN. |

### 2.2 Upgrade

For peer updates, place `NetelUpdater.exe` beside `Netel.exe`. Right-click the Netel tray icon and select **Check for updates**. Both peers must authenticate each other with their Netel public keys. The client verifies the developer signature before offering to restart now or install on exit. A verified package can be shared with authenticated friends even before installation.

**Publish current version** appears only on a numbered build when the active identity matches the built-in developer public key. It signs the local release for peers to request.

For a manual upgrade, follow these steps.

1. Exit Netel. If you use the VPN, disconnect the tunnel before exiting NetelV.
2. Back up `Netel.txt`, `Netel.fdb`, and any transferred files you want to keep. For a custom database location, check `DatabasePath`.
3. Replace `Netel.exe`. If you use the VPN, update both endpoints to the matching `NetelV.exe`.
4. Restart Netel. It updates the database schema when needed and retains your existing data.

### 2.3 Multiple Instances and Custom Configuration

The default configuration file is next to the executable. To specify a different file, run the following command.

~~~bat
Netel.exe "D:\NetelData\Netel.txt"
~~~

A relative `DatabasePath` is resolved from the configuration directory. Only one Netel instance can use a given database at a time. To run multiple instances, use a separate configuration and database for each and assign a different `Port` where possible. Netel tries subsequent ports if the configured port is in use.

## 3. First Launch and Connection

### 3.1 Create the Configuration, Database, and Local Identity

1. Put `Netel.exe` and `Firebird-x64` in a new runtime directory and double-click `Netel.exe`. A standard Windows account is sufficient.
2. After initialization, look for `Netel.txt` and `Netel.fdb`. The configuration contains app settings and the generated local `PeerId` (GUID). The database stores contacts, chat, and other local data.
3. Set your display name under **Settings → Profile** (设置 → 个人资料). Open **Settings → Current runtime settings** (设置 → 当前工作参数) to see the bound UDP port. The starting port is `49152` by default. If it is occupied, record the port Netel actually uses.
4. Open **Contacts → My identity** (联系人 → 我的身份) to see your Peer GUID. Back up the configuration and database together before reinstalling or migrating so you keep the same identity.

If Netel creates `Netel.txt` without `Netel.fdb`, read the startup error, then check directory permissions, the Firebird architecture, and the completeness of `Firebird-x64`. If Windows reports a missing Microsoft C++ runtime, install the matching x64 runtime and try again. [Microsoft Visual C++ Redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/)

### 3.2 Connect on the Same LAN First

Run Netel on both computers and allow its UDP traffic through Windows Firewall on the relevant network. Clients on the same broadcast domain discover each other automatically. Once the other peer appears, follow the [instructions for adding a contact](#62-add-a-contact). If the clients are on the same Wi-Fi but cannot see each other, check access point client isolation, the bound port, and the network configuration.

### 3.3 Host a WAN Discovery Node

The public build leaves `DiscoveryServerIP` blank. To discover new peers across networks, deploy a discovery node on a Windows computer you manage with a **publicly reachable UDP port**. The node runs the same `Netel.exe` and uses the same Firebird setup as the clients.

1. Run Netel on the node once to generate `Netel.txt` and `Netel.fdb`, then exit.
2. Set these values in the node's `Netel.txt`.

   ~~~ini
   Name=MyNetelDirectory
   Port=49152
   PeerListEnabled=True
   RelayServerEnabled=True
   ~~~

   `PeerListEnabled` enables the discovery directory. The example enables UDP relaying as a fallback for peers that cannot connect directly. For a directory-only node, set `RelayServerEnabled` to `False`.
3. Allow the inbound **UDP** port in the host firewall and in the security group if you use a cloud server. If a router has its own public IPv4 address, forward the public UDP port to the node's local IPv4 address and bound UDP port. Restart the node and check the bound port and directory and relay settings under **Current runtime settings**. Keep the discovery node online for WAN use.
4. Exit Netel on both client computers. In each client's `Netel.txt`, enter the same discovery node's public IPv4 address and public UDP port, then restart. Replace the example address `203.0.113.10` with your own public IPv4 address.

   ~~~ini
   DiscoveryServerIP=203.0.113.10
   DiscoveryServerPort=49152
   ~~~

   If the router's external port differs from the node's bound port, use the external port here. You can also save the settings under **Settings → Application settings** (设置 → 程序参数) and restart. Ordinary clients can keep `PeerListEnabled=False` and `RelayServerEnabled=False`.
5. On each client, open **Current runtime settings** to check the connection to the discovery node. Exchange Peer GUIDs, then use **Contacts** to look up and add each other. Netel prefers a direct path and can fall back to an enabled relay.

For additional candidate nodes, open **Tools → Peer database** (工具 → Peer 数据库), enter the node's GUID, IPv4 address, and UDP port, then select **Save as supernode** (保存超级节点). Keep `DiscoveryServerIP` and `DiscoveryServerPort` as bootstrap settings for new installations.

### 3.4 Check Startup

To verify a new deployment, run this PowerShell command to initialize the configuration and database and display the exit code. Check mode runs without opening the main window.

~~~powershell
$check = Start-Process .\Netel.exe -ArgumentList '--check-startup' -Wait -PassThru
$check.ExitCode
~~~

Exit code `0` indicates success. To check a particular configuration, run `Netel.exe <config-file> --check-startup`.

## 4. Configuration File

`Netel.txt` is a UTF-8 text file with one `Key=Value` entry per line. Lines starting with `#` or `;` are comments. Blank lines are ignored. Values may contain `=`. On startup, Netel fills in missing settings and retains unknown keys and handwritten comments.

### 4.1 Common Settings

| Key | Default | Description | Takes effect |
| --- | --- | --- | --- |
| `Name` | `Delphi P2P` | Local display name, 1–120 UTF-8 bytes | Restart |
| `Slogan` | Empty | One-line profile status, up to 240 bytes | Restart |
| `PeerId` | Empty | Local GUID. Netel generates and saves it if blank. | Restart |
| `IP` | `127.0.0.1` | Local IPv4 address for records. UDP binds to `0.0.0.0`. | Restart |
| `Port` | `49152` | Starting UDP port. Netel tries the next port if it is occupied. | Restart |
| `RdpListenPort` | `0` | Local TCP listen port for RDP forwarding. Zero assigns a port automatically. | Restart |
| `DatabasePath` | `Netel.fdb` | Firebird database path, relative to the configuration directory | Restart |
| `FirebirdLibrary` | `Firebird-x64/fbClient.dll` | Path to the Firebird client library | Restart |
| `ConnectionLogEnabled` | `True` | Write the connection log | Restart |
| `StableAnomalyLog` | `False` | Log Stable anomalies | Restart |
| `StableDiagnostics` | `False` | Enable detailed Stable diagnostics. Log volume can be high. | Restart |
| `WanHeartbeatSeconds` | `25` | WAN heartbeat interval, 1–86400 seconds | Restart |
| `LanHeartbeatSeconds` | `300` | LAN heartbeat interval, 1–86400 seconds | Restart |
| `DiscoveryServerIP` | Empty | IPv4 address of the discovery node or supernode | Restart |
| `DiscoveryServerPort` | `49152` | UDP port of the discovery node | Restart |
| `PeerListEnabled` | `False` | Offer a peer discovery directory | Restart |
| `RelayServerEnabled` | `False` | Relay UDP traffic for other peers | Restart |
| `RelaySource` / `RelayPeer` | Empty | Observed local and remote endpoints for an explicit relay route, as `IPv4:port`. Set both together. | Restart |
| `NetelVPort` | `42860` | Local NetelV UDP service port | Restart |
| `NetelVpnLocalIp` / `NetelVpnPeerIp` | Empty | Local and remote virtual IPv4 addresses for the VPN | Restart |
| `NetelVpnPeer` | Empty | Retired compatibility field | — |
| `ChatIncomingBubbleVariant` | `Primary` | Color variant for incoming message bubbles | Restart |
| `ChatOutgoingBubbleVariant` | `Secondary` | Color variant for outgoing message bubbles | Restart |
| `DesktopH264BitrateKbps` | `2000` | H.264 target bitrate for screen sharing, 250–20000 kb/s | Next encode |
| `DesktopH264RateMode` | `CBR` | `CBR` or `QVBR` | Next encode |
| `DesktopH264Quality` | `70` | QVBR target quality, 0–100 | Next encode |
| `Version` | — | Recorded running version, read-only | Automatic |
| `ActualUdpPort` | — | Recorded bound port, read-only | Automatic |

Bubble color variants are `Default`, `Neutral`, `Primary`, `Secondary`, `Accent`, `Info`, `Success`, `Warning`, and `Error`.

### 4.2 Change Settings

- Prefer **Settings → Application settings** (设置 → 程序参数). Netel validates values and checks for external changes before saving.
- To edit `Netel.txt` manually, exit first. Manual edits retain comments. Saving from the app while it is running may overwrite external edits.
- Port, database path, diagnostic, and heartbeat settings take effect on the next startup. The H.264 settings take effect on the next encode.

## 5. Interface Overview

~~~text
+----------+---------------------+-----------------------------+
| Messages | Submenu or list     | Conversation or feature     |
| Contacts |                     |                             |
| Files    |                     |                             |
| Blog     |                     |                             |
| Settings |                     |                             |
+----------+---------------------+-----------------------------+
~~~

- **Left navigation** has Messages (消息), Contacts (联系人), Files (文件), Blog, and Settings (设置).
- **Middle column** shows the current module's submenu and list, such as conversations or contacts.
- **Right workspace** shows the current chat, contact profile, or feature.
- **Title bar** shows the app and user names. On the right are pin on top, minimize, maximize, and close, in that order.
- **Taskbar and notification area.** The app stays in the taskbar when minimized. Click the notification area icon to restore it.
- **Closing the window exits Netel** and stops communications. Use the minimize button to keep it running.

## 6. Identity, Keys, and Contacts

### 6.1 My Identity

Open **Contacts → My identity** (联系人 → 我的身份).

- Select **Generate key** (生成密钥) to create your local P-256 identity. Netel encrypts the private key with Windows DPAPI for the current user before storing it in the database.
- The page shows your Peer GUID and public-key fingerprint. **Export public key** (导出公钥) writes a `name_GUID.p2pkey` file.
- When you import someone's `.p2pkey` file, Netel validates the GUID, name, algorithm, and curve point. If the contact already has a different key, Netel asks you to confirm the replacement.

> Only the Windows user who created the private key can decrypt it. Reinstalling Windows, switching accounts, or copying the database to another computer can make the old key inaccessible. In that case, generate a new key and ask contacts to import it again. Back up both the database and the Windows user profile.

### 6.2 Add a Contact

1. Exchange **Peer GUIDs** through a trusted channel such as chat or email.
2. On A, open **Contacts → Add contact** (联系人 → 添加好友).
3. Paste B's GUID and query or confirm it. Netel looks for B's name in discovery results, the directory node, or handshake data.
4. Enter a verification message and send the request.
5. On B, open **Contacts → New contacts** (联系人 → 新的好友), then approve or decline the request.
6. A receives the decision. If B approves, each appears in the other's contacts and Netel sets `P2P_PEER.IS_FRIEND`.

### 6.3 Exchange and Import Public Keys

Adding a contact alone does not verify the peer's identity. To get an **Encrypted · Peer authenticated** chat on both ends, each user should import the other's public key.

1. B exports `B_GUID.p2pkey` under **My identity** and sends it to A over a trusted channel.
2. A right-clicks B and selects **Import public key…** (导入公钥…), or opens the import action on B's profile. Select the file and confirm.
3. A exports a public key and B imports it the same way.

Once both sides import the keys, the private chat title shows **Encrypted · Peer authenticated** (已加密 · 对方已认证). If only one side imports a key, that side shows **Peer authenticated** and the other shows **Peer not authenticated**. With neither key imported, the connection may show **Plaintext · Peer not authenticated**.

> Screen sharing, remote control, unattended access, VPN, and live voice require an encrypted and authenticated connection. Netel disables or refuses these features if the connection is plaintext or peer authentication is missing.

### 6.4 Contact Context Menu

| Action | What it does |
| --- | --- |
| Send message (发消息) | Open or start a private chat with this contact |
| Start voice call (发起语音) | Start a live one-to-one call with an online, authenticated contact |
| Send file (发送文件) | Select a file to send |
| View Blog (查看 BLOG) | Open the contact's blog in the remote reader |
| View shared files (查看共享文件) | Browse files this contact shares with you |
| Start screen sharing (发起屏幕共享) | Open the screen sharing, assistance, control, and RDP submenu |
| VPN | Connect, disconnect, configure VPN settings, or view connection status |
| Remove contact (删除好友) | Remove the contact while keeping chat history |

For peers who have yet to become contacts, Netel shows applicable actions such as adding them or viewing their request.

## 7. Chat

### 7.1 Private Chat

1. Select an existing conversation under **Messages** (消息), or double-click a contact or select **Send message** (发消息) under **Contacts**.
2. Enter text in the composer at the bottom and press Enter or select Send.
3. A new conversation appears in the list once the first message is submitted successfully. If sending fails, Netel keeps the draft and shows the reason.
4. The title bar shows the peer's name and online status. Select the status to see the connection path, such as a direct LAN connection, a direct path established by hole punching, or a relay.

> Chat messages are delivered only while the peer is online. If the peer is offline, sending fails and Netel does not queue the message. Retry once the peer is online. Restarting Netel does not resend the message.

### 7.2 Images, Screenshots, and the Clipboard

- Use the image button by the composer to choose a JPEG or PNG. Netel converts it to JPEG with a longest edge of at most 1600 px and a file size of at most 240 KiB, then sends it as one image message.
- The screenshot button hides the Netel window and lets you select a screen region. Press Esc to cancel. Confirm the selection to attach the image, then select Send or press Enter.
- Press Ctrl+V in the composer to attach an image from the clipboard or paste text normally.
- Select a thumbnail in the chat history to view the full image. Both peers need a version that supports the image message format.

### 7.3 Voice Messages

- Hold **Push to talk** (按住说话) on the right of the chat header to record. Release it to send. Moving the pointer outside the button, losing mouse capture, or switching conversations cancels the recording.
- Incoming voice messages require manual playback. Select the voice message in the history.
- Voice recording and playback require `opus.dll`. Text and image messages still work without it.

### 7.4 Group Chat

- Select **Messages → New group chat** (消息 → 新建群聊), or choose **New group chat** from the conversation list.
- The group owner selects **Invite** (邀请) and picks contacts. The member list shows each member's name, GUID, and online status.
- The owner can remove members, disband the group, and rename it. Other members can leave the group or invite contacts if the interface allows it.
- The owner issues group state with a revision number. Members synchronize the latest state after reconnecting.
- For **Live group voice** (实时群语音), the owner creates a room from the group chat header. Members join as listeners and request the floor to speak. Only one member can speak at a time.

> Group messages are delivered only to online members. Netel does not resend missed messages when members reconnect.

### 7.5 Conversation Whiteboard

- Open **Conversation → Whiteboard** (会话 → 画板) in a private or group chat. Netel reuses one window for each conversation.
- Tools include pen, select/move, insert image, delete, open, and save. Choose line width and color at the top.
- Drag with the left mouse button to draw a stroke. Netel synchronizes it when you release the button. In selection mode, drag a stroke or image to move it. To insert an image, choose the file and click where it should go on the canvas.
- Save boards as `.p2pboard` files. When you open one, Netel validates it before replacing the visible objects and synchronizing them to online members.
- Board operations reach members who are online when submitted. Offline changes stay on the local computer or in an exported file.

### 7.6 Chat History and Local Aliases

- Scroll up to load older messages, 50 at a time.
- A local outgoing message shows **Submitted** (已提交) when the local sending service accepts it. This status does not indicate that the peer has read it.
- Edit a private chat's title to save a local alias. Clear it to restore the peer's display name. The alias only affects your own view.

## 8. File Transfer

### 8.1 Send a File

1. Open a private chat and select the paperclip beside the composer, or choose **Files → Send file…** (文件 → 发送文件…).
2. Select a file and confirm sending. The task appears under **Files → File transfers** (文件 → 文件传输).
3. The other person accepts the file and chooses where to save it. Shared-file downloads follow the workflow in [section 9](#9-shared-files).
4. You can close the transfer window while a transfer is running. Reopen it to see the latest progress.

### 8.2 Receive a File

On an incoming task marked **Waiting to receive** (等待接收), select **Receive…** (接收…) and choose a destination.

- If a file with the same name exists, confirm replacement or choose a new name or cancel.
- Netel writes to a `.part` file first. It renames the file to its final name only after the transfer completes and SHA-256 verification passes.
- To resume an interrupted transfer, accept it again. Netel keeps the checkpoint and `.part` file beside the target.

### 8.3 Manage Tasks

- Each task shows its direction, file name, peer, state, transferred and total bytes, percent complete, and speed.
- Right-click a task to remove it. Removing an active transfer stops local scheduling for that transfer.
- **Clear finished tasks** (清除已结束任务) removes completed, declined, and failed tasks in one operation.
- Task metadata lives in the `<database-name>.transfers` directory beside the database. Removing a task writes a `.removed` marker so it is not restored on restart.

### 8.4 Transfer Notes

- Netel computes the SHA-256 digest of the whole file before sending. Large files may spend several seconds in preparation.
- A full disk, locked destination, or missing permission appears on the task row. If writing fails on the receiver, the sender may remain in **Transferring** (传输中). Remove the task and send it again.
- Resume matching uses the transfer ID, peer, size, and digest. Editing the source file prevents resume.

## 9. Shared Files

### 9.1 Local Shares

1. Open **Files → Local shares** (文件 → 本机共享).
2. Choose a directory and enter a share name.
3. Choose who may access it.
   - **Public** (公开) allows any peer that can connect to you.
   - **Contacts** (好友) requires a contact and successful public-key verification on the current connection.
   - **Selected contacts** (指定的好友) allows the people you select individually.
4. Save. The share and access list persist across restarts.
5. Removing a share removes its access list. Downloads already underway continue.

> A share exposes only the immediate contents of the chosen directory. Netel rejects reparse points such as symbolic links and junctions and rejects invalid file names. Avoid sharing a parent directory that contains sensitive data.

### 9.2 Remote Shares

1. Open **Files → Remote shares** (文件 → 远端共享).
2. Select an online peer who has authorized you to access their shares.
3. Select **View shares** (查看共享), then open a share to see file names and sizes.
4. Select **Refresh directory** (刷新目录) to re-read the listing after files are added or removed.
5. Select a file, choose Download, and pick a destination. The download uses the standard file transfer window and supports resume.

> Remote listings are kept only in the current browser window. Query again after closing it, changing peers, or a failed refresh. If the owner revokes access, the old listing can no longer be used to download files.

## 10. Blog

### 10.1 Write Locally

1. Open **Blog → Local writing** (Blog → 本机写作).
2. Create a category and set its visibility.
   - **Private** (私密) allows only the author.
   - **Authenticated contacts** (认证好友) requires that the author has added the reader as a contact and that the current connection verifies the reader's public key.
   - **Everyone** (所有人) allows any peer that can connect to the author.
3. Create a post in Markdown. You can insert JPG, PNG, or BMP images. Netel normalizes them to JPEG and embeds them in the post.
4. Use **Preview / Back to editor** (预览 / 返回编辑) in the header. The preview uses the same rendering as the remote reader.
5. When you save, Netel commits the post and its referenced images in the same transaction.

### 10.2 Read a Remote Blog

1. Open **Blog → Remote reading** (Blog → 远端阅读).
2. Choose an online peer from the list. Netel checks whether your subscription is active, absent, or pending.
3. Subscribe or unsubscribe as needed. This changes your browsing list. The author's visibility settings still control access.
4. Open the post list and select a post. The reader retrieves images from the author in chunks on demand and only renders embedded images.
5. Turning the page, switching peers, or leaving the view clears the current post cache.

### 10.3 Manage Subscribers

1. Open **Blog → Manage subscribers** (Blog → 订阅者管理).
2. The table shows peer IDs, subscription status, and block status.
3. Select a row or enter a peer ID manually, then block or unblock that peer.
4. Blocked peers can check whether the blog exists, but lose access to post lists, titles, text, and images. Unsubscribing leaves the block in place.

> This version supports online reading only. It provides neither delivery notifications nor remote-blog replication. A change in visibility cannot retract content already delivered to a reader.

## 11. Screen Sharing, Remote Assistance, and RDP

### 11.1 Open Screen Sharing

Open **Screen** (屏幕) in a private chat header or right-click a contact and select **Start screen sharing** (发起屏幕共享).

| Action | What it does |
| --- | --- |
| Share my screen (H.264) (分享我的屏幕) | Invite the peer to view your screen using the default codec |
| Invite remote assistance (H.264) (邀请远程协助) | Invite the peer to view and control your screen |
| Request to view the peer's screen (H.264) (请求观看对方屏幕) | Ask to view the peer's screen |
| Request control of the peer's screen (H.264) (请求控制对方屏幕) | Ask to control the peer's screen |
| Share my screen (JPEG) (分享我的屏幕) and related JPEG actions | Offer the same operations using JPEG |
| Share with this group (向当前群聊分享屏幕) | Offer view-only sharing that group members can choose to watch |
| View the group share (H.264/JPEG) (观看群内分享) | Watch the current group's shared screen |
| Windows Remote Desktop sign-in (RDP) (Windows 远程登录) | Request permission for a native Windows Remote Desktop sign-in |
| Stop sharing, pause remote access, revoke keyboard and mouse control, or remove a group viewer | Manage an active session |

### 11.2 Share in Private Chat

1. The sharer chooses an encoder and monitor and sends the invitation.
2. The viewer chooses **View** (观看) or **Decline** (拒绝) in the chat.
3. If accepted, a separate viewing window opens with fit to window, original size, full screen, and exit options.
4. At original size, scrollbars appear where the image exceeds the window. The scroll position persists across frames.
5. The sharer's status strip shows the shared monitor, viewer count, and current controller.

### 11.3 Remote Control

- Only an authorized viewer can send keyboard and mouse input. Losing focus in the viewer window stops input forwarding and releases held keys.
- Control is limited to the selected monitor. Windows UAC prompts, the secure desktop, and system security key combinations such as Ctrl+Alt+Del are unsupported.
- The sharer can revoke keyboard and mouse control while keeping the session viewable, or stop local sharing entirely.
- **Emergency pause.** During sharing, press the global shortcut `Ctrl+Alt+F12` to pause H.264, JPEG, and RDP access and disconnect active sessions. If another app already owns the shortcut, registration can fail silently. Keep the on-screen pause option available too.

### 11.4 Unattended Access

Open **Settings → Unattended remote desktop** (设置 → 无人值守远程桌面).

- Add an authenticated contact and set their permissions individually. You can allow H.264/JPEG viewing or control, permit Windows RDP, choose a monitor, and set an expiration.
- Unattended access is off by default. Enable and save the grant to activate it. Revocation, expiry, removal as a contact, identity key changes, and pausing access invalidate the grant.
- Requests outside an existing grant still prompt for local confirmation.

### 11.5 Windows Remote Desktop (RDP)

1. The host must have Windows Remote Desktop enabled and run an edition that supports RDP hosting, such as Windows Pro or Enterprise.
2. In a private chat, choose **Windows Remote Desktop sign-in (RDP)** (Windows 远程登录（RDP）). The host approves the request.
3. Follow the prompt to open `mstsc` and connect to the local loopback port. Enter the remote Windows account credentials in the Windows client.
4. The remote host's local interactive desktop may lock. Save any work there before approving.
5. Either side can end the Windows Remote Desktop session. Pausing remote access ends it immediately.

> Netel relays the RDP TCP stream unchanged. Windows handles credentials and features such as clipboard and drive redirection. Allow RDP access only for trusted contacts and use it on networks you trust.

## 12. Voice

### 12.1 Live One-to-One Calls

1. Right-click a contact and select **Start voice call** (发起语音), or use the voice button on the contact profile.
2. The other user answers or declines in the incoming call window. Netel cancels unanswered calls after 30 seconds.
3. Both people can talk at once. The call window shows Opus bitrate, local audio path latency, APM availability, and AEC3, NS, and AGC switches.
4. Each call starts with acoustic echo cancellation (AEC3) and noise suppression (NS) on, and automatic gain control (AGC) off. The switches affect only the local side of the current call.
5. A hang-up on either side, a device failure, a change in authentication generation, or 10 seconds without valid audio ends the call.

> Voice requires `opus.dll`. If `NetelAudio.dll` is missing, the call still works with APM bypassed and software echo cancellation unavailable. Headphones can help, especially if the alternative is speakers.

### 12.2 Live Group Voice

1. Open the group chat and select **Live group voice** (实时群语音) in the header.
2. The group owner creates a room. Members join in listen-only mode.
3. Request the floor to speak. One person can speak at a time. When it passes to someone else, the previous speaker loses it.
4. The owner leaving, the speaker disconnecting, or a membership change ends the room or revokes the floor, as applicable.

## 13. VPN with NetelV

Use the VPN to access an office LAN from a remote computer or to link two computers directly through virtual adapters. See the [Netel VPN guide](Netel-VPN-Guide.en.md) for the complete example, including addresses, modes, ports, and a test with a third computer.

### 13.1 Start NetelV

1. Make sure `NetelV.exe` and `wintun.dll` are in the same directory.
2. Run `NetelV.exe` **as administrator**.
3. Choose the mode (point-to-point, LAN client, or LAN proxy), prefix, and UDP listen port. Select **Start listening** (启动监听).
4. Confirm that NetelV shows `127.0.0.1:42860` or the port you configured.
5. Netel and NetelV must use the same port on each computer. The two computers may use different ports.

### 13.2 Configure and Authorize the VPN

1. In Netel, open **Contacts**, right-click the contact, and choose **VPN → VPN settings** (VPN → VPN 参数设置). Enter the local virtual IPv4 address, the peer's virtual IPv4 address, and the local NetelV listen port, then save.
2. On the receiving side, open **Settings → VPN access permissions** (设置 → VPN 访问权限), add the initiating peer, and select **Allow automatic access** (允许自动接入).
3. When both users are online with an authenticated connection, one authorized side selects **VPN → Connect VPN** (VPN → 建立 VPN).
4. Open **VPN → VPN connection status** (VPN → VPN 连接状态) to view the current tunnel, addresses, and errors.

### 13.3 Disconnect and Recover

- Select **VPN → Disconnect VPN** (VPN → 断开 VPN). On a normal disconnect, NetelV removes the tunnel's routing and proxy changes and restores forwarding settings.
- To prevent future access, remove the contact's grant under **VPN access permissions**. Disconnecting alone leaves the grant in place.
- NetelV defaults to point-to-point mode after a restart. Select the correct mode and start listening before accessing the LAN again.
- Force-quitting NetelV may leave routes, Proxy ARP, or IPv4 forwarding settings behind. Inspect them with `route print` and `arp -a` and clean up the changes if needed.

> Proxy mode provides access to other hosts on the destination subnet. Confirm the subnet's address plan and grant access only to trusted contacts.

## 14. Settings and Tools

### 14.1 Profile

Change your display name, status, or avatar. Saving takes effect immediately. Profile information synchronizes in both directions when contacts come online.

### 14.2 Application Settings

View or edit configuration file values for your name, ports, database, logs, H.264, and other features. Netel checks for external edits and rejects invalid values before saving. Some settings require a restart.

### 14.3 Current Runtime Settings

View the version, configured UDP port, bound UDP port, RDP listen port, discovery node status, and directory and relay settings. Start here when diagnosing a connection issue.

### 14.4 Stable Statistics

Stable is Netel's reliable transport layer. Its statistics show the online state, connection generation, RTT, congestion window, bytes in flight and queued, acknowledgment, packet-loss, retransmission, and PTO counts, and receive high-water mark for each peer. Use them to investigate whether a stalled or slow connection is related to the link, packet loss, or the send window.

### 14.5 Peer Database

- The view shows a read-only snapshot of the local `P2P_PEER` table, including GUIDs, names, LAN and WAN endpoints, and contact and supernode flags.
- Enter a Peer GUID, IPv4 address, and UDP port to query the directory manually and record the result.
- Use **Identify** (识别) to identify the peer at an entered address. You can save it as a supernode or remove its local designation.
- **Refresh local table** (刷新本地表) rereads the local database without querying the network.

### 14.6 Connection Logs

Connection logging is on by default. Netel stores the logs in the configuration directory.

- `Netel.Connection.<display-name>.log` rolls over at 4 MiB into numbered files such as `...000001.log`.
- Logs record the startup version, executable SHA-256, ports, LAN and WAN candidates, directory queries, direct-connection timeouts, hole punching, relaying, handshake rejections, and Stable readiness.
- Logs contain sensitive values, including Peer GUIDs, internal and external IP addresses, and ports. Review what you share with support.

If you need detailed transfer diagnostics, temporarily set `StableAnomalyLog=True` or `StableDiagnostics=True`. Reproduce the issue, then turn the setting off. The log is `Netel.stable-<GUID>.log` in the configuration directory.

## 15. Troubleshooting

| Symptom | What to check |
| --- | --- |
| Both sides are online, but Netel keeps showing **Checking** or **Offline** (检测中 / 离线) | Check UDP firewall rules on both peers and the discovery node, the ports actually bound, WAN discovery settings, and access point client isolation. |
| Connected, but messages fail to send | Check whether the chat header displays **Online** (在线) or **Encrypted** (已加密). Stable may still be initializing. Check the send window and bytes in flight in Stable statistics, and confirm that the other person still has you as a contact. |
| The peer appears offline after restarting | Verify that both `PeerId` values are unchanged and each computer still uses its original database. Wait for the next directory recheck, which runs every 20 seconds by default. |
| **No contact is available for sending** (当前没有可发送的联系人) | The peer is offline or Stable is not ready. Netel has no offline message queue. Try again when the peer comes online. |
| A call fails immediately | Verify that x64 `opus.dll` is present and the default communications device is available. When APM is missing, Netel bypasses it and can still connect a call. |
| Screen sharing is black or freezes after one frame | Check whether the host is locked or showing the secure desktop, whether a monitor was removed, and whether remote access is paused. Check the desktop diagnostics log. |
| RDP cannot connect | Verify that Windows Remote Desktop is enabled on the remote host, that it runs an edition such as Pro, and that TCP port 3389 is available. Check whether the one-time grant expired or the local `RdpListenPort` is occupied. |
| VPN connection fails | Confirm that NetelV runs as administrator, `wintun.dll` is present, the local ports match between apps on each endpoint, and the permission is enabled. Check the VPN status and logs. |
| The database is busy or cannot open | Check for an instance using the same database. Starting again brings that instance forward. Check for leftover processes and file permissions. |
| Configuration error on startup | Look for a line that does not follow `Key=Value` or has an invalid value. Correct the reported line or remove it so Netel restores the default. |
| A contact reports **Signature failed** (签名失败) after you switch computers | The identity's private key is tied to the Windows user through DPAPI. Generate a new identity and have contacts reimport your public key. |

## 16. Known Limitations and Security Notes

1. **Online delivery only.** Private messages, group messages, and whiteboard operations have no offline send queue. Sending to offline peers fails without retaining a pending operation. Restarting Netel does not resend it.
2. **Contacts are not a universal access control.** A reachable peer outside your contact list may be able to initiate private chat or request a file transfer if they know your GUID. Keep your GUID private and decline unfamiliar requests.
3. **Authenticated encryption requires a key exchange.** Without the peer's public key, a connection may be plaintext or encrypted without peer authentication. Exchange public keys in both directions before using remote control, VPN, or live voice.
4. **Plaintext mode is for diagnostics.** The debug plaintext setting applies only to the current run. Keep it disabled in regular use.
5. **RDP is a full Windows sign-in.** Windows handles credentials, clipboard access, and drive redirection. Grant access only to trusted contacts.
6. **VPN changes system networking.** NetelV requires administrator privileges and can configure virtual adapters, routes, IPv4 forwarding, and Proxy ARP. A crash can leave settings behind. Review the recovery steps before using these features.
7. **IPv4.** Discovery, relaying, hole punching, and RDP forwarding use IPv4. An IPv6-only network is unsupported.
8. **One instance per database.** To use more than one identity, set up independent directories and databases.
9. **Manual updates.** Replace the executable yourself and keep `Netel.txt`, `Netel.fdb`, and `Firebird-x64`.
10. **Logs contain sensitive data.** Redact Peer GUIDs, internal and external IP addresses, and ports before releasing connection logs.

## 17. Back Up and Restore

Exit Netel before backing up these files.

- `Netel.txt` for the configuration
- `Netel.fdb` for chat, contacts, shares, blog data, and encrypted identity data
- `<database-name>.transfers` for incomplete file tasks, if needed
- Exported `.p2pboard` whiteboards and `.p2pkey` public keys, if any

To restore, put the files back at their original relative locations, verify that the `Firebird-x64` directory is complete, and start Netel.

> Restoring the database on a different Windows account or computer does not restore access to the DPAPI-protected private key. Open **My identity**, generate a new key, and ask contacts to reimport your public key.

## 18. Remote Screen Viewing and Windows Sign-In

- **The host is unlocked.** Use H.264 remote screen viewing to see the current Windows desktop. A configured unattended grant removes the need for the host to confirm each request.
- **The host is locked.** Choose **Windows Remote Desktop sign-in (RDP)** and follow the Windows prompts. H.264 screen viewing requires an unlocked desktop, including when unattended access is enabled.
