import SwiftUI
import RealityKit
import Combine

// Keep the same SceneObject struct as before
struct SceneObject: Identifiable {
    let id = UUID()
    var name: String
    var entity: Entity?
    var color: UIColor
    var isVisible: Bool = true
    var opacity: Float = 1.0
    var category: ObjectCategory
    
    enum ObjectCategory: String, CaseIterable {
        case organs = "Organs"
        case vessels = "Blood Vessels"
        case respiratory = "Respiratory"
        case lymphatic = "Lymphatic"
        case other = "Other"
    }
}

@MainActor
class STLViewerViewModel: ObservableObject {
    @Published var sceneObjects: [SceneObject] = []
    @Published var selectedObjectID: UUID?
    @Published var isLoading = true
    /// The overall scale applied to the loaded anatomy model.  A value of `1.0`
    /// means the model will be rendered at its native size.  Previously this
    /// default was `0.01`, which dramatically scaled the model down.  Because the
    /// source models provided to this app are authored at life‑size, the
    /// default value has been increased to 1.0 so that the anatomy appears
    /// at its intended scale when first loaded.
    @Published var modelScale: Float = 1.0

    /// Euler rotation (in radians) around the x‑axis.  Bind this from the
    /// settings UI to allow users to manually rotate the entire model.  When any
    /// of the rotation values change the `updateModelRotation()` method should
    /// be invoked to recompute the quaternion and apply it to `mainModelEntity`.
    @Published var rotationX: Float = 0.0
    /// Euler rotation (in radians) around the y‑axis.
    @Published var rotationY: Float = 0.0
    /// Euler rotation (in radians) around the z‑axis.
    @Published var rotationZ: Float = 0.0
    @Published var loadError: String?
    
    // Enhanced cutting plane parameters
    @Published var cuttingPlanePosition: SIMD3<Float> = [0, 0, 0] {
        didSet {
            updateCuttingPlaneMaterial()
        }
    }
    @Published var cuttingPlaneNormal: SIMD3<Float> = [0, 0, 1] {
        didSet {
            updateCuttingPlaneMaterial()
        }
    }
    @Published var cuttingPlaneEnabled: Bool = false {
        didSet {
            updateCuttingPlaneMaterial()
        }
    }
    
    // Legacy support - computed property for Z-axis cutting
    var cuttingPlaneZ: Float {
        get { cuttingPlanePosition.z }
        set { 
            cuttingPlanePosition.z = newValue
            cuttingPlaneNormal = [0, 0, 1]
        }
    }
    
    private var rootEntity: Entity?
    private var mainModelEntity: Entity?
    
    func setupContent(_ content: RealityViewContent) async {
        // Create a root entity that will contain our loaded model.  Instead of
        // adding it directly to the RealityView content, we attach it to an
        // AnchorEntity anchored in the world.  Anchoring to the world ensures
        // that the model remains stationary relative to the room even as the
        // user moves their head.
        rootEntity = Entity()
        rootEntity!.position = [0, 1.5, -2]

        let worldAnchor = AnchorEntity(world: matrix_identity_float4x4)
        worldAnchor.addChild(rootEntity!)
        content.add(worldAnchor)
        
        // Add lighting
        let lightEntity = Entity()
        var lightComponent = DirectionalLightComponent()
        lightComponent.color = .white
        lightComponent.intensity = 5000
        
        lightEntity.components[DirectionalLightComponent.self] = lightComponent
        lightEntity.transform.rotation = simd_quatf(angle: -.pi/4, axis: [1, 0, 0])
        content.add(lightEntity)
    }
    
    // Load model from file URL
    func loadAnatomyModelFromFile(_ fileURL: URL) async {
        await MainActor.run {
            isLoading = true
            loadError = nil
        }
        
        do {
            print("Loading model from: \(fileURL)")
            
            // Load the USDZ file directly from the URL
            let anatomyModel = try await Entity.init(contentsOf: fileURL)
            
            print("Model loaded successfully from file!")
            
            // Scale the model to the current modelScale.
            anatomyModel.scale = [modelScale, modelScale, modelScale]

            // Create a grabbable handle (simple box) below the model
            let handle = ModelEntity(mesh: .generateBox(size: 0.1), materials: [SimpleMaterial(color: .gray.withAlphaComponent(0.5), isMetallic: false)])
            handle.position = SIMD3<Float>(0, -0.15, 0) // Place below model
            handle.generateCollisionShapes(recursive: true)
            handle.components[InputTargetComponent.self] = InputTargetComponent()

            // Parent the model to the handle
            handle.addChild(anatomyModel)

            // Store reference to the model entity so other parts of the app can access it
            mainModelEntity = anatomyModel
            
            // Store original model for cutting plane restoration
            storeOriginalModel()

            // Apply any pending rotations to the newly loaded model so that sliders in the settings view reflect the correct orientation.
            updateModelRotation()

            // Add the handle (with model as child) to our root entity anchored in the world.
            rootEntity?.addChild(handle)
            print("Handle and model added to scene")
            
            // Process hierarchy and store original materials
            await processHierarchy(entity: anatomyModel, parentName: "")
            

            
            await MainActor.run {
                isLoading = false
                print("Loaded \(sceneObjects.count) anatomical structures")
            }
            
        } catch {
            print("[DEBUG] Error loading anatomy model: \(error)")
            await MainActor.run {
                isLoading = false
                loadError = "Failed to load model: \(error.localizedDescription)"
                print("Error loading model: \(error)")
            }
        }
    }
    
    // Keep all the other methods from the original (processHierarchy, etc.)
    private func processHierarchy(entity: Entity, parentName: String) async {
        let skipNames = ["Geom", "Materials", "Anatomy_Model_Root", "Collection"]
        
        if skipNames.contains(entity.name) {
            for child in entity.children {
                await processHierarchy(entity: child, parentName: parentName)
            }
            return
        }
        
        if entity.components[ModelComponent.self] != nil {
            let organName = entity.name
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
            
            if organName.lowercased().contains("label") {
                return
            }
            
            let color = getColorForOrgan(organName)
            
            if entity is ModelEntity {
                applyColorToEntity(entity, color: color)
            }
            
            let category = getCategoryForOrgan(organName)
            
            // Do NOT add InputTargetComponent or collision shapes to children/organs
            // entity.generateCollisionShapes(recursive: false)
            // entity.components[InputTargetComponent.self] = InputTargetComponent()
            
            let sceneObject = SceneObject(
                name: formatOrganName(organName),
                entity: entity,
                color: color,
                category: category
            )
            
            await MainActor.run {
                sceneObjects.append(sceneObject)
                print("Appended sceneObject: \(sceneObject.name), visible: \(sceneObject.isVisible), category: \(sceneObject.category.rawValue)")
            }
        }
        
        for child in entity.children {
            await processHierarchy(entity: child, parentName: entity.name)
        }
    }
    
    // Include all the helper methods from the original
    private func formatOrganName(_ name: String) -> String {
        let formatted = name
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        
        return formatted.split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined(separator: " ")
    }
    
    private func getColorForOrgan(_ name: String) -> UIColor {
        let lowercased = name.lowercased()
        
        switch lowercased {
        case let n where n.contains("heart"):
            return .systemRed
        case let n where n.contains("lung"):
            return .systemPink
        case let n where n.contains("artery") || n.contains("aorta"):
            return .systemRed.withAlphaComponent(0.8)
        case let n where n.contains("vein"):
            return .systemBlue
        case let n where n.contains("airway") || n.contains("trachea"):
            return .systemCyan
        case let n where n.contains("esophagus"):
            return .systemOrange
        case let n where n.contains("lymph"):
            return .systemGreen
        case let n where n.contains("thyroid"):
            return .systemPurple
        case let n where n.contains("vessel"):
            return .systemIndigo
        default:
            return .systemGray
        }
    }
    
    private func getCategoryForOrgan(_ name: String) -> SceneObject.ObjectCategory {
        let lowercased = name.lowercased()
        
        switch lowercased {
        case let n where n.contains("artery") || n.contains("vein") || n.contains("vessel") || n.contains("aorta"):
            return .vessels
        case let n where n.contains("lung") || n.contains("airway") || n.contains("trachea"):
            return .respiratory
        case let n where n.contains("lymph") || n.contains("node"):
            return .lymphatic
        case let n where n.contains("heart") || n.contains("esophagus") || n.contains("thyroid"):
            return .organs
        default:
            return .other
        }
    }
    
    private func applyColorToEntity(_ entity: Entity, color: UIColor) {
        if let modelEntity = entity as? ModelEntity {
            if var material = modelEntity.model?.materials.first as? PhysicallyBasedMaterial {
                material.baseColor = .init(tint: color)
                material.roughness = 0.7
                material.metallic = 0.0
                modelEntity.model?.materials = [material]
            } else if var material = modelEntity.model?.materials.first as? UnlitMaterial {
                material.color = .init(tint: color)
                modelEntity.model?.materials = [material]
            } else {
                var material = PhysicallyBasedMaterial()
                material.baseColor = .init(tint: color)
                material.roughness = 0.7
                material.metallic = 0.0
                modelEntity.model?.materials = [material]
            }
        }
    }
    
    func toggleObjectVisibility(_ objectID: UUID) {
        guard let index = sceneObjects.firstIndex(where: { $0.id == objectID }) else { return }
        
        sceneObjects[index].isVisible.toggle()
        
        if let entity = sceneObjects[index].entity {
            entity.isEnabled = sceneObjects[index].isVisible
        }
    }
    
    func showAll() {
        for index in sceneObjects.indices {
            sceneObjects[index].isVisible = true
            sceneObjects[index].entity?.isEnabled = true
        }
        print("showAll called: Set all sceneObjects to visible")
    }
    
    func hideAll() {
        for index in sceneObjects.indices {
            sceneObjects[index].isVisible = false
            sceneObjects[index].entity?.isEnabled = false
        }
        print("hideAll called: Set all sceneObjects to hidden")
    }
    
    func updateModelScale(_ newScale: Float) {
        modelScale = newScale
        mainModelEntity?.scale = [newScale, newScale, newScale]
    }

    /// Recompute and apply a rotation quaternion from the current Euler angles.
    /// Call this method whenever `rotationX`, `rotationY` or `rotationZ` changes.
    func updateModelRotation() {
        guard let model = mainModelEntity else { return }
        // Create quaternions for each axis.  Note that `simd_quatf(angle:axis:)`
        // expects the angle in radians.  The multiplications are performed in
        // order X * Y * Z to apply rotations relative to the model's local
        // coordinate system.  Multiplying quaternions is not commutative; the
        // order here yields intuitive behaviour when adjusting sliders.
        let qx = simd_quatf(angle: rotationX, axis: SIMD3<Float>(1, 0, 0))
        let qy = simd_quatf(angle: rotationY, axis: SIMD3<Float>(0, 1, 0))
        let qz = simd_quatf(angle: rotationZ, axis: SIMD3<Float>(0, 0, 1))
        model.transform.rotation = qx * qy * qz
    }

    /// Convenience setters invoked from the UI when the user adjusts rotation
    /// sliders.  These methods convert degrees into radians and trigger a
    /// rotation update.  The public setters accept degrees for ease of use in
    /// SwiftUI sliders.
    func setRotationX(degrees: Float) {
        rotationX = degrees * Float.pi / 180
        updateModelRotation()
    }
    func setRotationY(degrees: Float) {
        rotationY = degrees * Float.pi / 180
        updateModelRotation()
    }
    func setRotationZ(degrees: Float) {
        rotationZ = degrees * Float.pi / 180
        updateModelRotation()
    }

    // Enhanced cutting plane using mesh slicing
    func updateCuttingPlaneMaterial() {
        guard cuttingPlaneEnabled else {
            // Restore original model when disabled
            restoreOriginalModel()
            return
        }
        
        // Create slicing plane from current parameters
        let plane = SlicingPlane(point: cuttingPlanePosition, normal: simd_normalize(cuttingPlaneNormal))
        
        // Apply slicing to the main model
        if let mainModel = mainModelEntity as? ModelEntity {
            if let slicedModel = sliceModelEntity(mainModel, by: plane) {
                // Replace the original model with the sliced version
                if let parent = mainModel.parent {
                    parent.removeChild(mainModel)
                    parent.addChild(slicedModel)
                    mainModelEntity = slicedModel
                }
            }
        }
    }
    
    // Store original model for restoration
    private var originalModelEntity: ModelEntity?
    
    private func storeOriginalModel() {
        if let mainModel = mainModelEntity as? ModelEntity {
            originalModelEntity = mainModel
        }
    }
    
    private func restoreOriginalModel() {
        if let original = originalModelEntity,
           let current = mainModelEntity,
           let parent = current.parent {
            parent.removeChild(current)
            parent.addChild(original)
            mainModelEntity = original
        }
    }
    

    
    // Medical imaging plane presets
    func setAxialPlane() {
        cuttingPlaneNormal = [0, 1, 0]  // Y-axis (horizontal cuts)
        cuttingPlanePosition.y = 0
    }
    
    func setSagittalPlane() {
        cuttingPlaneNormal = [1, 0, 0]  // X-axis (left/right cuts)
        cuttingPlanePosition.x = 0
    }
    
    func setCoronalPlane() {
        cuttingPlaneNormal = [0, 0, 1]  // Z-axis (front/back cuts)
        cuttingPlanePosition.z = 0
    }
    
    // Get model bounds for slider ranges
    func getModelBounds() -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
        guard let bounds = mainModelEntity?.visualBounds(relativeTo: nil) else { return nil }
        return (min: bounds.min, max: bounds.max)
    }
}



