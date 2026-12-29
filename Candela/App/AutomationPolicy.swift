import Foundation
import Observation

struct AutomationError: LocalizedError {
  let code: String
  let message: String
  var errorDescription: String? { message }

  init(_ code: String, _ message: String) {
    self.code = code
    self.message = message
  }
}

/// One grant for local programs running as this user. Only Settings edits it.
@MainActor @Observable
final class AutomationPolicy {
  private struct Grants: Codable {
    var enabled = false
    var awake = false
    var displayAwake = false
    var lidClosed = false
    var readDisplays = false
    var brightness = false
    var contrast = false
    var audio = false
    var configuration = false
    var requireAC = false
    var maxHours = 8
    var minimumBattery = 20

    // Suspend all access with the master switch. Revoking a particular
    // permission also revokes its dependents, including in older saved grants.
    mutating func clearDependentPermissions() {
      if !awake {
        displayAwake = false
        lidClosed = false
      }
      if !readDisplays {
        brightness = false
        contrast = false
        audio = false
        configuration = false
      }
    }
  }

  private static let key = "automation.grants"
  private let defaults: UserDefaults
  @ObservationIgnored var changed: (() -> Void)?
  private var grants: Grants {
    didSet {
      defaults.set(try? JSONEncoder().encode(grants), forKey: Self.key)
      changed?()
    }
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if let data = defaults.object(forKey: Self.key) as? Data,
       var saved = try? JSONDecoder().decode(Grants.self, from: data),
       (1...24).contains(saved.maxHours), (10...90).contains(saved.minimumBattery) {
      saved.clearDependentPermissions()
      grants = saved
    } else {
      grants = Grants()
    }
  }

  func reset() { grants = Grants() }
  var enabled: Bool {
    get { grants.enabled }
    set { grants.enabled = newValue }
  }
  var awake: Bool {
    get { grants.awake }
    set {
      var updated = grants
      updated.awake = newValue
      if !newValue { updated.clearDependentPermissions() }
      grants = updated
    }
  }
  var displayAwake: Bool {
    get { grants.displayAwake }
    set { grants.displayAwake = newValue }
  }
  var lidClosed: Bool {
    get { grants.lidClosed }
    set { grants.lidClosed = newValue }
  }
  var readDisplays: Bool {
    get { grants.readDisplays }
    set {
      var updated = grants
      updated.readDisplays = newValue
      if !newValue { updated.clearDependentPermissions() }
      grants = updated
    }
  }
  var brightness: Bool {
    get { grants.brightness }
    set { grants.brightness = newValue }
  }
  var contrast: Bool {
    get { grants.contrast }
    set { grants.contrast = newValue }
  }
  var audio: Bool {
    get { grants.audio }
    set { grants.audio = newValue }
  }
  var configuration: Bool {
    get { grants.configuration }
    set { grants.configuration = newValue }
  }
  var requireAC: Bool {
    get { grants.requireAC }
    set { grants.requireAC = newValue }
  }
  var maxHours: Int {
    get { grants.maxHours }
    set { grants.maxHours = newValue }
  }
  var minimumBattery: Int {
    get { grants.minimumBattery }
    set { grants.minimumBattery = newValue }
  }
}
