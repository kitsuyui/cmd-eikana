//
//  ShortcutsController.swift
//  ⌘英かな
//
//  MIT License
//  Copyright (c) 2016 iMasanari
//

import Cocoa

var shortcutList: [CGKeyCode: [KeyMapping]] = [:]

var keyMappingList: [KeyMapping] = []

/// 設定の保存先。テストでは記録するだけの UserDefaults に差し替える
var settingsDefaults = UserDefaults.standard

func saveKeyMappings() {
  KeyMappingListEditor.save(keyMappingList, to: settingsDefaults)
}

func keyMappingListToShortcutList() {
  shortcutList = KeyMappingListEditor.shortcutTable(from: keyMappingList)

  #if DEBUG
    for val in keyMappingList where val.enable {
      print("\(val.input.keyCode): \(val.input.toString()) => \(val.output.toString())")
    }
  #endif
}

class ShortcutsController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
  @IBOutlet weak var tableView: NSTableView!

  override func mouseDown(with event: NSEvent) {
    activeKeyTextField?.blur()
  }

  func numberOfRows(in tableView: NSTableView) -> Int {
    return keyMappingList.count
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    // AppKit can request the previous last row while a deletion reloads the table.
    guard let id = tableColumn?.identifier, keyMappingList.indices.contains(row) else { return nil }
    let mapping = keyMappingList[row]

    if let cell = tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView {
      switch id.rawValue {
      case "input", "output":
        let value = id.rawValue == "input" ? mapping.input : mapping.output

        let textField = cell.subviews[0] as! KeyTextField

        textField.stringValue = value.toString()
        textField.shortcut = value
        textField.saveAddress = (row: row, id: id.rawValue)
        textField.isAllowModifierOnly = id.rawValue == "input"

      case "mapping-menu":
        let button = cell.subviews[0] as! MappingMenu

        button.row = row

        button.target = self
        button.action = #selector(ShortcutsController.remove(_:))

      case "enable":
        let button = cell.subviews[0] as! NSButton

        button.state = mapping.enable ? .on : .off
        button.tag = row
        button.target = self
        button.action = #selector(ShortcutsController.toggleEnable(_:))

      default:
        break
      }

      return cell
    }
    return nil
  }
  @objc func toggleEnable(_ sender: NSButton) {
    guard keyMappingList.indices.contains(sender.tag) else { return }
    keyMappingList[sender.tag].enable.toggle()
    tableReload()
  }

  @objc func remove(_ sender: MappingMenu) {
    activeKeyTextField?.blur()

    guard let row = sender.row, keyMappingList.indices.contains(row) else { return }
    if let operation = MappingMenuOperation(rawValue: sender.selectedTag()) {
      keyMappingList = KeyMappingListEditor.apply(operation, at: row, to: keyMappingList)
    }

    tableReload()
  }

  func tableReload() {
    tableView.reloadData()
    keyMappingListToShortcutList()
    saveKeyMappings()
  }

  @IBAction func quit(_ sender: AnyObject) {
    NSApplication.shared.terminate(self)
  }

  @IBAction func addRow(_ sender: AnyObject) {
    keyMappingList = KeyMappingListEditor.adding(to: keyMappingList)
    tableReload()
  }
}
