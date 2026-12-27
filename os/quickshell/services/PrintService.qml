pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// CUPS & IPP Everywhere print service backed by native `anid-sysd print`.
// Starts CUPS on demand so idle RAM remains 0 MB when disabled.
Singleton {
    id: root

    property bool cupsRunning: false
    property bool avahiRunning: false
    property bool saneAvailable: false
    property string defaultPrinter: ""
    property var printers: []
    property var jobs: []
    property var discovered: []

    property bool busy: false
    property bool discovering: false
    property string statusNotice: ""
    property string lastError: ""

    readonly property string sysdBin: `${Quickshell.env("HOME")}/.local/bin/anid-sysd`

    function clearMessages(): void {
        root.lastError = ""
        root.statusNotice = ""
    }

    function refresh(): void {
        if (statusProc.running) return
        statusProc.exec([root.sysdBin, "print", "status"])
    }

    function discoverPrinters(): void {
        if (discoverProc.running) return
        root.clearMessages()
        root.discovering = true
        discoverProc.exec([root.sysdBin, "print", "discover"])
    }

    function setDaemonEnabled(enabled: bool): void {
        root._runAction(
            [root.sysdBin, "print", enabled ? "daemon-start" : "daemon-stop"],
            enabled ? "CUPS printing service started" : "CUPS stopped (0 MB idle RAM)",
            enabled
        )
    }

    function addPrinter(name: string, uri: string): void {
        root._runAction([root.sysdBin, "print", "add", name, uri], `Added printer ${name}`, false)
    }

    function removePrinter(name: string): void {
        root._runAction([root.sysdBin, "print", "remove", name], `Removed printer ${name}`, false)
    }

    function setDefaultPrinter(name: string): void {
        root._runAction([root.sysdBin, "print", "default", name], `${name} set as default printer`, false)
    }

    function togglePausePrinter(printer): void {
        if (!printer || !printer.name) return
        const act = printer.enabled ? "pause" : "resume"
        root._runAction([root.sysdBin, "print", act, printer.name],
            printer.enabled ? `Paused ${printer.name}` : `Resumed ${printer.name}`, false)
    }

    function setOptions(printerName: string, media: string, sides: string, colorMode: string): void {
        const cmd = [root.sysdBin, "print", "set-options", printerName]
        if (media) cmd.push(`--media=${media}`)
        if (sides) cmd.push(`--sides=${sides}`)
        if (colorMode) cmd.push(`--color=${colorMode}`)
        root._runAction(cmd, `Updated print defaults for ${printerName}`, false)
    }

    function printTestPage(printerName: string): void {
        root._runAction([root.sysdBin, "print", "test-page", printerName], `Sent test page to ${printerName}`, false)
    }

    function cancelJob(jobId: string): void {
        root._runAction([root.sysdBin, "print", "cancel-job", jobId], `Cancelled job ${jobId}`, false)
    }

    function cancelAllJobs(printerName = ""): void {
        const cmd = [root.sysdBin, "print", "cancel-all"]
        if (printerName) cmd.push(printerName)
        root._runAction(cmd, "Cancelled pending print jobs", false)
    }

    function _runAction(cmd: var, okMsg: string, discoverAfter: bool): void {
        if (actionProc.running) return
        root.clearMessages()
        root.busy = true
        actionProc.okMsg = okMsg
        actionProc.discoverAfter = discoverAfter
        actionProc.exec(cmd)
    }

    Process {
        id: statusProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((text || "").trim())
                    if (d && d.ok) {
                        root.cupsRunning = !!d.cupsRunning
                        root.avahiRunning = !!d.avahiRunning
                        root.saneAvailable = !!d.saneAvailable
                        root.defaultPrinter = d.defaultPrinter || ""
                        root.printers = d.printers || []
                        root.jobs = d.jobs || []
                    }
                } catch (_e) {}
            }
        }
    }

    Process {
        id: discoverProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.discovering = false
                try {
                    const d = JSON.parse((text || "").trim())
                    if (d && d.ok) {
                        root.discovered = d.printers || []
                        if (root.discovered.length === 0)
                            root.statusNotice = "No USB or network printers responded right now."
                    } else if (d && d.error) {
                        root.lastError = d.error
                    }
                } catch (e) {
                    root.lastError = "Discovery parse error"
                }
            }
        }
        onExited: root.discovering = false
    }

    Process {
        id: actionProc
        property string okMsg: ""
        property bool discoverAfter: false
        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false
                try {
                    const d = JSON.parse((text || "").trim())
                    if (d && d.ok) {
                        root.statusNotice = d.message || actionProc.okMsg
                        root.refresh()
                        if (actionProc.discoverAfter)
                            root.discoverPrinters()
                    } else if (d && d.error) {
                        root.lastError = d.error
                    }
                } catch (_e) {}
            }
        }
        onExited: root.busy = false
    }
}
