import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var vm: PowerMonitorViewModel!
    private var widgetController: DesktopWidgetWindowController!
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessory policy gives us a clean Desktop Widget + Menu Bar item without cluttering Cmd-Tab
        NSApp.setActivationPolicy(.accessory)

        vm = PowerMonitorViewModel()
        widgetController = DesktopWidgetWindowController(vm: vm)

        setupMenuBarExtra()
        widgetController.show()
    }

    private func setupMenuBarExtra() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            button.title = String(format: "⚡ %.1fW", vm.latest.systemTotalWatts)
        }

        vm.onStatusTextChanged = { [weak self] text in
            self?.statusItem.button?.title = text
        }

        let menu = NSMenu()

        let showItem = NSMenuItem(title: "Show Power Widget", action: #selector(showWidget), keyEquivalent: "p")
        showItem.target = self
        menu.addItem(showItem)

        let toggleLayoutItem = NSMenuItem(title: "Toggle Compact / Full Inspector", action: #selector(toggleExpanded), keyEquivalent: "e")
        toggleLayoutItem.target = self
        menu.addItem(toggleLayoutItem)

        menu.addItem(.separator())

        let pinMenu = NSMenu()
        for mode in WindowPinMode.allCases {
            let item = NSMenuItem(title: mode.rawValue, action: #selector(selectPinMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            pinMenu.addItem(item)
        }
        let pinParent = NSMenuItem(title: "Placement Mode", action: nil, keyEquivalent: "")
        pinParent.submenu = pinMenu
        menu.addItem(pinParent)

        let exportItem = NSMenuItem(title: "Export CSV History…", action: #selector(exportCSV), keyEquivalent: "s")
        exportItem.target = self
        menu.addItem(exportItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit MacPower", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func showWidget() {
        widgetController.show()
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleExpanded() {
        vm.isExpanded.toggle()
        widgetController.show()
    }

    @objc private func selectPinMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mode = WindowPinMode(rawValue: raw) {
            vm.pinMode = mode
        }
    }

    @objc private func exportCSV() {
        vm.exportCSVInteractive()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

@main
struct MacPowerEntry {
    static func main() {
        if CommandLine.arguments.contains("--dump") {
            let sampler = HardwareSampler()
            _ = sampler.sample()
            usleep(250_000)
            let snap = sampler.sample()
            let store = PowerHistoryStore()
            store.record(snap)
            let (pts, stats) = store.fetchSummaryHistory(window: .fifteenMinutes)

            print("=== MacPower Hardware Snapshot (\(snap.chipBrand)) ===")
            print(String(format: "System Total: %.2f W (SMC PSTR: %.2f W)", snap.systemTotalWatts, snap.smcFilteredTotalWatts))
            print(String(format: "Wall DC-In:   %.2f W (%.2f V × %.3f A) [%@ %dW]",
                         snap.dcInWatts, snap.dcInVolts, snap.dcInAmps,
                         snap.battery.adapterDescription, snap.battery.adapterRatedWatts))
            print(String(format: "Battery:      %.0f%% (%+.2f W, %.2f V, %.1f °C, %d cycles)",
                         snap.battery.stateOfChargePercent, snap.battery.batteryNetWatts,
                         snap.battery.voltageVolts, snap.battery.temperatureCelsius, snap.battery.cycleCount))
            print(String(format: "Subsystems:   CPU %.2fW | GPU %.2fW (IOReport %.2fW) | Disp %.2fW | DRAM %.2fW | SLC %.2fW | SSD %.2fW | I/O %.2fW",
                         snap.cpuWatts, snap.gpuWatts, snap.gpuIOReportWatts, snap.displayWatts,
                         snap.dramWatts, snap.socFabricWatts, snap.ssdWatts, snap.boardAndIOWatts))
            print("Monitored Hardware Rails: \(snap.rails.count)")
            let topRails = snap.rails.filter { !$0.isBudgetCap }.sorted { $0.watts > $1.watts }.prefix(10)
            for r in topRails {
                let vStr = r.volts.map { String(format: "%.3fV", $0) } ?? "—"
                let aStr = r.amps.map { String(format: "%.3fA", $0) } ?? "—"
                print(String(format: "  [%@] %-30@ %7.3f W  (%@, %@)",
                             r.key, (r.label as NSString), r.watts, vStr, aStr))
            }
            print(String(format: "SQLite DB: %@ (%d pts in 15m window, Mean %.2fW, Peak %.2fW)",
                         store.databasePath, pts.count, stats.avgWatts, stats.maxWatts))
            return
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
