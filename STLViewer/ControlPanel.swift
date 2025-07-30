import SwiftUI
import RealityKit

struct ModelSelectionView: View {
    @ObservedObject var viewModel: STLViewerViewModel
    
    var body: some View {
        VStack(spacing: 20) {
            Text("Select a Model")
                .font(.headline)
                .padding(.top)
            
            ForEach(STLViewerViewModel.bundledModels, id: \.fileName) { model in
                Button(action: {
                    Task {
                        await viewModel.loadBundledModel(model)
                    }
                }) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "cube.box.fill")
                                .font(.title2)
                                .foregroundColor(.blue)
                            
                            VStack(alignment: .leading) {
                                Text(model.name)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                
                                Text(model.description)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            
                            Spacer()
                            
                            if viewModel.selectedModel?.fileName == model.fileName {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        }
                        .padding()
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(viewModel.selectedModel?.fileName == model.fileName ? 
                                      Color.blue.opacity(0.1) : Color.gray.opacity(0.1))
                        )
                    }
                }
                .buttonStyle(.plain)
            }
            
            Divider()
                .padding(.vertical)
            
            // Load from file option
            Button(action: {
                // This would open a file picker - implementation depends on platform
                print("Load from file not yet implemented")
            }) {
                HStack {
                    Image(systemName: "folder.badge.plus")
                    Text("Load from File...")
                }
            }
            .buttonStyle(.bordered)
            
            Spacer()
        }
        .padding()
    }
}

struct ControlPanel: View {
    @ObservedObject var viewModel: STLViewerViewModel
    @State private var selectedTab = 0
    @State private var searchText = ""
    
    var body: some View {
        VStack(spacing: 0) {
            // Tab selector
            Picker("View", selection: $selectedTab) {
                Text("Models").tag(0)
                Text("Objects").tag(1)
                Text("Settings").tag(2)
            }
            .pickerStyle(.segmented)
            .padding()
            
            if viewModel.isLoading {
                ProgressView("Loading anatomy model...")
                    .padding()
            } else {
                ScrollView {
                    switch selectedTab {
                    case 0:
                        ModelSelectionView(viewModel: viewModel)
                    case 1:
                        ObjectListView(viewModel: viewModel, searchText: $searchText)
                    case 2:
                        SettingsView(viewModel: viewModel)
                    default:
                        EmptyView()
                    }
                }
                .frame(maxHeight: 400)
            }
        }
    }
}

struct ObjectListView: View {
    @ObservedObject var viewModel: STLViewerViewModel
    @Binding var searchText: String
    
    var filteredObjects: [SceneObject] {
        if searchText.isEmpty {
            return viewModel.sceneObjects
        } else {
            return viewModel.sceneObjects.filter {
                $0.name.localizedCaseInsensitiveContains(searchText)
            }
        }
    }
    
    var body: some View {
        VStack(spacing: 15) {
            // Search bar
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Search objects...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(.horizontal)
            
            // Quick actions
            HStack {
                Button("Show All") {
                    viewModel.showAll()
                }
                
                Button("Hide All") {
                    viewModel.hideAll()
                }
            }
            .buttonStyle(.bordered)
            
            // Flat list of objects
            ForEach(filteredObjects) { object in
                ObjectRow(object: object, viewModel: viewModel)
            }
        }
    }
}

struct ObjectRow: View {
    let object: SceneObject
    @ObservedObject var viewModel: STLViewerViewModel
    
    var body: some View {
        HStack {
            // Color indicator
            Circle()
                .fill(Color(object.color))
                .frame(width: 20, height: 20)
            
            // Object name
            Text(object.name)
                .font(.subheadline)
                .foregroundColor(object.isVisible ? .primary : .secondary)
            
            Spacer()
            
            // Visibility toggle
            Button(action: {
                viewModel.toggleObjectVisibility(object.id)
            }) {
                Image(systemName: object.isVisible ? "eye.fill" : "eye.slash.fill")
                    .foregroundColor(object.isVisible ? .primary : .secondary)
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}

struct SettingsView: View {
    @ObservedObject var viewModel: STLViewerViewModel
    
    // Local state for model scale.  This is initialised from the view model on
    // appearance.  The slider range has been widened to accommodate life‑size
    // values.  Users can adjust the scale between 0.1× and 2×.
    @State private var modelScale: Float = 1.0

    // Local state for rotation sliders expressed in degrees.  These values
    // initialise from the view model's stored radian values in onAppear.  When
    // modified the corresponding setter on the view model converts them to
    // radians and applies the rotation to the model.
    @State private var rotationXDeg: Float = 0.0
    @State private var rotationYDeg: Float = 0.0
    @State private var rotationZDeg: Float = 0.0
    
    var body: some View {
        VStack(spacing: 20) {
            Text("Settings")
                .font(.headline)
            
            VStack(alignment: .leading, spacing: 16) {
                // Scale slider
                VStack(alignment: .leading, spacing: 8) {
                    Text("Model Scale: \(modelScale, specifier: "%.2f")x")
                        .font(.subheadline)
                    Slider(value: $modelScale, in: 0.1...2.0, step: 0.05) { _ in
                        viewModel.updateModelScale(modelScale)
                    }
                    Text("Adjust if model is too large or small")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }


                // Rotation sliders
                VStack(alignment: .leading, spacing: 8) {
                    Text("Rotation")
                        .font(.subheadline)
                        .bold()
                    // X axis
                    HStack {
                        Text("X: \(Int(rotationXDeg))°")
                            .frame(width: 80, alignment: .leading)
                        Slider(value: $rotationXDeg, in: -180...180, step: 1) { _ in
                            viewModel.setRotationX(degrees: rotationXDeg)
                        }
                    }
                    // Y axis
                    HStack {
                        Text("Y: \(Int(rotationYDeg))°")
                            .frame(width: 80, alignment: .leading)
                        Slider(value: $rotationYDeg, in: -180...180, step: 1) { _ in
                            viewModel.setRotationY(degrees: rotationYDeg)
                        }
                    }
                    // Z axis
                    HStack {
                        Text("Z: \(Int(rotationZDeg))°")
                            .frame(width: 80, alignment: .leading)
                        Slider(value: $rotationZDeg, in: -180...180, step: 1) { _ in
                            viewModel.setRotationZ(degrees: rotationZDeg)
                        }
                    }
                    Button("Reset Rotation") {
                        rotationXDeg = 0
                        rotationYDeg = 0
                        rotationZDeg = 0
                        viewModel.setRotationX(degrees: 0)
                        viewModel.setRotationY(degrees: 0)
                        viewModel.setRotationZ(degrees: 0)
                    }
                    .buttonStyle(.bordered)
                    Text("Rotate the model around each axis")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            
            VStack(alignment: .leading, spacing: 10) {
                Text("Statistics")
                    .font(.subheadline)
                    .bold()
                
                HStack {
                    Text("Total Objects:")
                    Spacer()
                    Text("\(viewModel.sceneObjects.count)")
                        .foregroundColor(.secondary)
                }
                
                HStack {
                    Text("Visible:")
                    Spacer()
                    Text("\(viewModel.sceneObjects.filter { $0.isVisible }.count)")
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(Color.gray.opacity(0.1))
            .cornerRadius(10)
            
            Spacer()
        }
        .padding()
        .onAppear {
            // Initialise sliders from the view model's stored values.  Convert
            // radians back into degrees for display.
            modelScale = viewModel.modelScale
            // Convert stored radian values back into degrees for display
            rotationXDeg = viewModel.rotationX * 180 / Float.pi
            rotationYDeg = viewModel.rotationY * 180 / Float.pi
            rotationZDeg = viewModel.rotationZ * 180 / Float.pi
        }
    }
}
