import SwiftUI
import RealityKit

/// Presents the immersive 3D content.  The view model is supplied from the
/// application so that it can also be shared with other scenes (for example
/// the control panel window).  This view is responsible solely for loading
/// content and displaying error overlays.  The control panel itself is shown
/// in a separate window that the user can reposition.
struct ImmersiveView: View {
    @ObservedObject var viewModel: STLViewerViewModel
    @State private var planeMagnificationState: [UUID: CGFloat] = [:]

    var body: some View {
        RealityView { content in
            await viewModel.setupContent(content)
        }
        .task {
            // Debug bundle contents
            viewModel.debugBundleContents()
            
            // Load from the selected file URL
            if let fileURL = FileURLManager.shared.selectedFileURL {
                await viewModel.loadAnatomyModelFromFile(fileURL)
            } else {
                // Load the first bundled model by default
                if let firstModel = STLViewerViewModel.bundledModels.first {
                    print("Attempting to load bundled model: \(firstModel.name)")
                    await viewModel.loadBundledModel(firstModel)
                } else {
                    print("No bundled models available")
                }
            }
        }
        .gesture(
            DragGesture()
                .targetedToAnyEntity()
                .onChanged { value in
                    if let planeID = viewModel.cuttingPlaneID(for: value.entity),
                       let planeEntity = nearestCuttingPlaneEntity(from: value.entity),
                       let parent = planeEntity.parent {
                        let newPosition = value.convert(value.location3D, from: .local, to: parent)
                        planeEntity.position = newPosition
                        viewModel.updateCuttingPlaneTransform(id: planeID)
                    } else if let parent = value.entity.parent {
                        value.entity.position = value.convert(value.location3D, from: .local, to: parent)
                    }
                }
        )
        .gesture(
            RotateGesture3D()
                .targetedToAnyEntity()
                .onChanged { value in
                    let quatd = value.rotation.quaternion
                    let axis = simd_normalize(simd_float3(Float(quatd.imag.x), Float(quatd.imag.y), Float(quatd.imag.z)))
                    let angle = Float(quatd.angle)
                    if let planeID = viewModel.cuttingPlaneID(for: value.entity),
                       let planeEntity = nearestCuttingPlaneEntity(from: value.entity) {
                        let adjustedAngle = angle * 0.15
                        let rotation = simd_quatf(angle: adjustedAngle, axis: axis)
                        planeEntity.orientation = rotation * planeEntity.orientation
                        viewModel.updateCuttingPlaneTransform(id: planeID)
                    } else {
                        let adjustedAngle = angle * 0.2
                        let quatf = simd_quatf(angle: adjustedAngle, axis: axis)
                        value.entity.orientation = quatf * value.entity.orientation
                    }
                }
        )
        .gesture(
            MagnifyGesture()
                .targetedToAnyEntity()
                .onChanged { value in
                    if let planeID = viewModel.cuttingPlaneID(for: value.entity),
                       let planeEntity = nearestCuttingPlaneEntity(from: value.entity) {
                        let previous = planeMagnificationState[planeID] ?? 1.0
                        let delta = Float(value.magnification - previous)
                        planeMagnificationState[planeID] = value.magnification
                        let normal = cuttingPlaneNormal(for: planeEntity)
                        let displacement = normal * (delta * 0.2)
                        planeEntity.position += displacement
                        viewModel.updateCuttingPlaneTransform(id: planeID)
                    } else {
                        // Pinch to scale the entity (handle/model)
                        let newScale = max(0.05, min(5.0, value.entity.scale.x * Float(value.magnification)))
                        value.entity.scale = SIMD3<Float>(repeating: newScale)
                    }
                }
                .onEnded { value in
                    if let planeID = viewModel.cuttingPlaneID(for: value.entity) {
                        planeMagnificationState.removeValue(forKey: planeID)
                    }
                }
        )
        .overlay(alignment: .bottom) {
            // Only display the error overlay within the immersive view.  The
            // control panel itself is presented in its own window.
            if let error = viewModel.loadError {
                Text(error)
                    .foregroundColor(.white)
                    .padding()
                    .background(Color.red.opacity(0.8))
                    .cornerRadius(10)
            }
        }
        .overlay(alignment: .topLeading) {
            CuttingPlaneHUD(viewModel: viewModel)
                .padding()
        }
    }

    private func nearestCuttingPlaneEntity(from entity: Entity) -> Entity? {
        if entity.components[CuttingPlaneComponent.self] != nil {
            return entity
        }
        return entity.parent.flatMap { nearestCuttingPlaneEntity(from: $0) }
    }

    private func cuttingPlaneNormal(for entity: Entity) -> SIMD3<Float> {
        let transform = entity.transformMatrix(relativeTo: nil)
        let normal = SIMD3<Float>(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z)
        let length = simd_length(normal)
        return length > 0 ? normal / length : SIMD3<Float>(0, 1, 0)
    }
}
