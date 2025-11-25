import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationView {
            Form {
                // MARK: - Activity Tracking Section
                Section {
                    Toggle("Walking", isOn: $settings.trackWalking)
                        .toggleStyle(SwitchToggleStyle(tint: .blue))
                    
                    Toggle("Running", isOn: $settings.trackRunning)
                        .toggleStyle(SwitchToggleStyle(tint: .blue))
                    
                    Toggle("Cycling", isOn: $settings.trackCycling)
                        .toggleStyle(SwitchToggleStyle(tint: .blue))
                    
                    Toggle("Driving", isOn: $settings.trackAutomotive)
                        .toggleStyle(SwitchToggleStyle(tint: .blue))
                    
                    Toggle("Stationary", isOn: $settings.trackStationary)
                        .toggleStyle(SwitchToggleStyle(tint: .blue))
                    
                    Toggle("Unknown", isOn: $settings.trackUnknown)
                        .toggleStyle(SwitchToggleStyle(tint: .blue))
                } header: {
                    Label("Track Activity Modes", systemImage: "figure.walk")
                } footer: {
                    Text("Select which activity types should be tracked. Disabled activities will not record GPS points.")
                        .font(.caption)
                }
                
                // MARK: - Auto Tracking Section
                Section {
                    Toggle("Automatically Begin Tracking", isOn: $settings.autoStartTracking)
                        .toggleStyle(SwitchToggleStyle(tint: .green))
                } header: {
                    Label("Auto Tracking", systemImage: "play.circle")
                } footer: {
                    Text("When enabled, tracking will start automatically when the app launches.")
                        .font(.caption)
                }
                
                // MARK: - Actions Section
                Section {
                    Button(role: .destructive) {
                        settings.resetToDefaults()
                    } label: {
                        HStack {
                            Image(systemName: "arrow.counterclockwise")
                            Text("Reset to Defaults")
                        }
                    }
                } header: {
                    Text("Actions")
                }
                
                // MARK: - Info Section
                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.secondary)
                    }
                    
                    HStack {
                        Text("Queue Status")
                        Spacer()
                        Text("Active")
                            .foregroundColor(.green)
                    }
                } header: {
                    Text("App Information")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    SettingsView()
}
