Network PC Manager - Shutdown Agent
====================================

This is the standalone shutdown agent for Network PC Manager.
No Python installation required - everything is bundled.

Quick Start (Agent Only)
------------------------
1. Right-click "install.bat" and select "Run as administrator"
   IMPORTANT: Must be run as Administrator. The script will NOT auto-elevate.
   If you forget, you will get a clear error message telling you what to do.
2. Enter a passphrase (min 8 characters) when prompted
3. Enter a port number or press Enter for the default (9876)
4. Done! The agent is running and will auto-start at system startup (no login required).

Optional PC Bootstrap (Agent, AI Assistants, Remote Access)
----------------------------------------------------------
1. Right-click "bootstrap.bat" and select "Run as administrator" from your
   own Windows administrator account.
2. Select your Windows settings and programs. Each program from
   setup_packages.json has its own checkbox. Google Chrome is checked by
   default. Claude Code requires Git for Windows.
3. For RustDesk, enter and confirm a permanent password in the masked dialog.
   The script displays the RustDesk ID after setup.
4. Sign in to your AI assistants. Use the administrator CLI shortcuts.
   For ChatGPT Desktop, use Start > Run as administrator and verify Full access.
5. Review bootstrap.log for each step's result. Retry individual components
   by running bootstrap.bat again.

Windows Home can use RustDesk. RDP hosting requires Windows Pro or another
supported edition and uses the existing Windows account password.

Test it:
    Open a browser and go to: http://localhost:9876/health

How It Works
------------
install.bat is a thin launcher that runs install.ps1 (PowerShell).
All logic is in the .ps1 file, which is easier to read and debug.

Troubleshooting
---------------
A log file is written next to install.bat in the same folder:
    install.log

If the installer fails, open that file for step-by-step details.
Common issues:
- "Not running as administrator" -> Right-click the .bat, choose "Run as administrator"
- "shutdown_agent.exe not found"  -> Make sure install.bat, install.ps1, and shutdown_agent.exe
                                     are all in the same folder

What Gets Installed
-------------------
- Executable:    C:\Program Files\NetworkPCManager\shutdown_agent.exe
- Scheduled Task: "NetworkPCManager-ShutdownAgent" (runs at system startup as SYSTEM)
- Firewall Rule:  "NetworkPCManager-ShutdownAgent" (allows inbound TCP on chosen port)
- Environment Var: NETWORK_PC_MANAGER_AGENT_PASSPHRASE (system-level)

Uninstall
---------
Right-click "uninstall.bat" and select "Run as administrator".
This removes everything cleanly (task, firewall rule, env var, files).

Ollama LLM Setup (Optional)
----------------------------
To turn this PC into a local LLM inference server:
1. Right-click "install_ollama.bat" and select "Run as administrator"
2. Wait for Ollama to download and install
3. Enter a model name when prompted (default: llama3.2:3b)
4. Done! The OpenAI-compatible API is available at http://<this-pc-ip>:11434/v1

What gets installed:
- Ollama (via official installer)
- Scheduled Task: "NetworkPCManager-Ollama" (runs at startup, no login required)
- Firewall Rule: "NetworkPCManager-Ollama" (allows inbound TCP on port 11434)
- Environment Var: OLLAMA_HOST=0.0.0.0 (listen on all interfaces)

You can manage the LLM endpoint from the Network PC Manager web UI.

More Info
---------
https://github.com/TimoIllusion/network-pc-manager
