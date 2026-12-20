# Starlink Status Windows Client v1.3.1

A step-by-step guide for Windows beginners. This community-proposed PowerShell 7 client sends ping measurements and optional Starlink dish and speed-test data to [Starlink Status](https://starlinkstatus.space/). It supports Windows x64 and Windows ARM64, including Windows running in Parallels on an Apple Silicon Mac.

**Before you begin:** You need a Windows computer connected to your Starlink network, an internet connection, and a Starlink Status API key. The API key is **not** your Starlink account password.

## Step 1: Register for a Starlink Status account and get an API key

**Do this first, before installing anything.** The client cannot upload measurements without an API key.

1. Open [Starlink Status](https://starlinkstatus.space/) in your web browser.
2. Register an account using your email address, a username, and a password.
3. Look for a verification email. Follow the instructions to verify your account. Check your spam or junk folder if you cannot find it.
4. After verification, look for a **second email containing your API key**, as described in the [original project's registration instructions](https://github.com/Tysonpower/starlinkstatus).
5. Keep the key somewhere private for Step 6. **Do not share it, paste it into a GitHub issue, or upload it to a repository.**

If the emails do not arrive, check spam/junk and the service's account instructions before continuing. The account website may change its registration screens over time.

## Step 2: Install PowerShell 7

PowerShell is the program that runs the monitoring script. Windows PowerShell 5.1 is not sufficient for this version.

1. Click the Windows **Start** button and type `PowerShell 7`.
2. If it is already installed, open it and skip to Step 3.
3. Otherwise, open **Windows PowerShell**, paste the command below, and press **Enter**:

   ```powershell
   winget install --id Microsoft.PowerShell --source winget
   ```

4. Follow any installation prompts. Close the window, then use Start to open **PowerShell 7** (or enter `pwsh`).
5. Check the version:

   ```powershell
   $PSVersionTable.PSVersion
   ```

   The major version should be **7 or higher**.

For alternative installers and supported platforms, see [Microsoft's PowerShell installation guide](https://learn.microsoft.com/en-us/powershell/scripting/install/install-powershell-on-windows).

## Step 3: Download and unpack the Windows client

1. Download the Windows client package from the project's GitHub release or repository.
2. In **File Explorer**, open your **Downloads** folder.
3. Right-click the downloaded ZIP and select **Extract All**.
4. Open the extracted folder named `windowsinstall`. You should see:

   - `Starlink_Status_Client.ps1` (the monitoring program)
   - `Install-StarlinkStatus.ps1` (guided setup)
   - `Test-StarlinkStatus.ps1` (checks your setup)
   - `README.md` (this guide)

5. Keep these files together. For a permanent installation, move the `windowsinstall` folder somewhere convenient, such as `Documents\StarlinkStatus`.

**Tip:** In File Explorer, click the folder's address bar, type `pwsh`, and press Enter. A PowerShell 7 window should open in that folder. Alternatively, open PowerShell 7 and use `cd` to navigate to the folder.

## Step 4: Download grpcurl (optional, for dish information)

`grpcurl` lets the client read information from your Starlink dish (Dishy). Skip this step if you only want ping monitoring.

1. Open the [official grpcurl downloads page](https://github.com/fullstorydev/grpcurl/releases).
2. Open the latest release and expand **Assets** if necessary.
3. Choose the **Windows** ZIP for your computer:
   - Most regular Windows PCs: `windows_x86_64`.
   - Windows ARM64, such as Parallels on an M1/M2/M3/M4 Mac: `windows_arm64`.
4. Download the ZIP, right-click it, and select **Extract All**.
5. Copy **`grpcurl.exe`** from the extracted folder into the **same `windowsinstall` folder** as `Starlink_Status_Client.ps1`.

To check it, run:

```powershell
.\grpcurl.exe --version
```

If you see a version number, the executable is available. Dishy access also requires network access to `192.168.100.1:9200`.

## Step 5: Download Ookla Speedtest CLI (optional)

Speedtest measures download and upload performance. **It uses data**, so leave it disabled if you have a limited-data connection.

1. Open the [official Ookla Speedtest CLI page](https://www.speedtest.net/apps/cli).
2. Under **Windows**, choose **Download for Windows**. The official Windows CLI is an **x64** download; on Windows ARM64 it may run using Windows x64 emulation.
3. Extract the downloaded ZIP using **Extract All**.
4. Copy **`speedtest.exe`** into the same `windowsinstall` folder as the client script.
5. Check the version:

   ```powershell
   .\speedtest.exe --version
   ```

6. If needed, run `.\speedtest.exe --accept-license --accept-gdpr` once to accept the CLI's terms.

**You do not need to install curl, GNU Parallel, or the Go SDK.** Neither optional executable is included in this package.

## Step 6: Save your API key securely

Make sure PowerShell 7 is open in the `windowsinstall` folder (Step 3).

Run the guided setup:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Install-StarlinkStatus.ps1
```

1. The installer checks whether the optional tools are present.
2. When asked **Create TheKey.txt now?**, type `y` and press Enter.
3. Paste the API key from the Starlink Status email when prompted. The input is hidden.
4. The installer creates a local file called **`TheKey.txt`** in the same folder.

**Important:** `TheKey.txt` must contain only your API key. Never publish or commit it. Restrict access to the file on shared computers. If the file already exists, the installer leaves it unchanged.

## Step 7: Check your installation

Run:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Test-StarlinkStatus.ps1
```

Look for:

- **PowerShell 7+: True**
- **Key file exists: True**
- `grpcurl found` if you installed grpcurl
- `speedtest found` if you installed Speedtest
- **HTTP 200** for the server list and geolocation services
- **Dishy TCP 9200 reachable: True** if you intend to collect Dishy data

Warnings about optional tools can be ignored if you do not plan to use them. This diagnostic **does not upload data or run a speed test**.

## Step 8: Send your first measurements

Start with **one run**. This is easier to troubleshoot than continuous monitoring.

**Basic ping and geolocation only:**

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -o
```

**Include Dishy data** (if you installed grpcurl):

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -d -o
```

**Include Dishy and Speedtest** (if both optional tools are installed):

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -d -s -o
```

The client shows progress as it retrieves servers, pings them, collects optional data and uploads the result. A successful upload should show **HTTP 200** and an API success response. If the key is rejected, check Step 1 and Step 6.

## Step 9: Start continuous monitoring (optional)

Once a single run works, use:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -d -s -i 900
```

- `-k TheKey.txt`: read the key from the file.
- `-d`: collect Dishy data (optional).
- `-s`: run Ookla Speedtest (optional).
- `-i 900`: collect low-resolution data approximately every 15 minutes.
- `-o`: run once instead of continuously.
- `-v`: show extra, concise diagnostic information.

Remove `-d` or `-s` if you skipped those installations. To stop, press **Ctrl+C**. Keep the PowerShell window open while monitoring; this package does not configure automatic startup.

The client aims to collect high-resolution ping/Dishy data every 15 seconds. Longer operations may cause samples to be skipped, rather than overlapping. Speedtest is limited to 60 seconds per attempt. Daily logs are saved under `logs/` and retained for 14 days.

## Troubleshooting

**"Script is not digitally signed"**: Downloaded scripts may be blocked by Windows. Review the scripts and use the commands above with `-ExecutionPolicy Bypass` for that invocation. This may not override an organization-enforced policy.

**"grpcurl not found" or "speedtest not found"**: Check that the correct `.exe` file is in the same folder as the scripts. Run Step 7 again.

**Dishy not reachable**: Confirm the computer is connected to your Starlink network and can reach `192.168.100.1:9200`. Check virtual-machine networking if using Parallels.

**"API Key NOT VALID"**: Confirm that you registered, verified your email, and copied the actual API key, not the filename or your account password. Check that `TheKey.txt` contains one line only.

**Speedtest takes a while**: It transfers data and may take tens of seconds. Use `-o` to test once, or omit `-s` to disable it.

**Logs and privacy**: The API key is redacted in normal logs, but logs can include network information. Do not share them publicly without reviewing their contents.

## For GitHub contributors

Do **not** upload `TheKey.txt`, logs, downloaded executables, or third-party ZIP files. The installer does not automatically download dependencies or configure scheduled tasks. Review upstream licensing and contribution expectations before merging.
