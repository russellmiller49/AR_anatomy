import Foundation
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

// Bundled model information
struct BundledModel {
    let name: String
    let fileName: String
    let description: String
}

@MainActor
class STLViewerViewModel: ObservableObject {
    @Published var sceneObjects: [SceneObject] = []
    @Published var selectedObjectID: UUID?
    @Published var isLoading = true
    @Published var selectedModel: BundledModel?
    
    // Available bundled models
    static let bundledModels = [
        BundledModel(name: "Y-Stent Patient", fileName: "Y-stent_patient", description: "Y-shaped stent patient model"),
        BundledModel(name: "Lymph Node Anatomy", fileName: "Lymph_node_anatomy", description: "Detailed lymph node anatomy")
    ]
    /// The overall scale applied to the loaded anatomy model.
    @Published var modelScale: Float = 1.0
    @Published var rotationX: Float = 0.0
    @Published var rotationY: Float = 0.0
    @Published var rotationZ: Float = 0.0
    @Published var loadError: String?
    
    private var rootEntity: Entity?
    private var mainModelEntity: Entity?
    
    func setupContent(_ content: RealityViewContent) async {
        rootEntity = Entity()
        rootEntity!.position = [0, 1.5, -2]
        let worldAnchor = AnchorEntity(world: matrix_identity_float4x4)
        worldAnchor.addChild(rootEntity!)
        content.add(worldAnchor)
        let lightEntity = Entity()
        var lightComponent = DirectionalLightComponent()
        lightComponent.color = .white
        lightComponent.intensity = 5000
        lightEntity.components[DirectionalLightComponent.self] = lightComponent
        lightEntity.transform.rotation = simd_quatf(angle: -.pi/4, axis: [1, 0, 0])
        content.add(lightEntity)
    }
    
    func clearCurrentModel() {
        rootEntity?.children.forEach { child in
            if child.components[ModelComponent.self] != nil || child.children.contains(where: { $0.components[ModelComponent.self] != nil }) {
                child.removeFromParent()
            }
        }
        sceneObjects.removeAll()
        mainModelEntity = nil
        selectedObjectID = nil
    }
    
    func loadBundledModel(_ model: BundledModel) async {
        await MainActor.run {
            clearCurrentModel()
        }
        var modelURL: URL? = nil
        // First try without subdirectory
        modelURL = Bundle.main.url(forResource: model.fileName, withExtension: "usdz")
        // If not found, try in Models subdirectory
        if modelURL == nil {
            modelURL = Bundle.main.url(forResource: "Models/\(model.fileName)", withExtension: "usdz")
        }
        // If still not found, try with full path
        if modelURL == nil {
            modelURL = Bundle.main.url(forResource: model.fileName, withExtension: "usdz", subdirectory: "Models")
        }
        guard let finalURL = modelURL else {
            await MainActor.run {
                loadError = "Could not find bundled model: \(model.fileName).usdz. Make sure it's included in the app bundle."
                isLoading = false
                print("Failed to find model. Searched paths:")
                print("- \(model.fileName).usdz")
                print("- Models/\(model.fileName).usdz")
                print("- Models subdirectory")
            }
            return
        }
        await MainActor.run {
            selectedModel = model
        }
        await loadAnatomyModelFromFile(finalURL)
    }
    
    func loadAnatomyModelFromFile(_ fileURL: URL) async {
        await MainActor.run {
            isLoading = true
            loadError = nil
        }
        do {
            print("Loading model from: \(fileURL)")
            let anatomyModel = try await Entity.init(contentsOf: fileURL)
            print("Model loaded successfully from file!")
            
            // Preserve original scale and materials for remeshed models
            let shouldPreserveOriginal = shouldPreserveOriginalMaterials(fileURL)
            
            if !shouldPreserveOriginal {
                anatomyModel.scale = [modelScale, modelScale, modelScale]
            } else {
                // For remeshed models, use a more conservative scale
                let remeshedScale = calculateAppropriateScale(for: anatomyModel)
                anatomyModel.scale = [remeshedScale, remeshedScale, remeshedScale]
                print("[DEBUG] Applied remeshed model scale: \(remeshedScale)")
            }
            
            let handle = ModelEntity(mesh: .generateBox(size: 0.1), materials: [SimpleMaterial(color: .gray.withAlphaComponent(0.5), isMetallic: false)])
            handle.position = SIMD3<Float>(0, -0.15, 0)
            handle.generateCollisionShapes(recursive: true)
            handle.components[InputTargetComponent.self] = InputTargetComponent()
            handle.addChild(anatomyModel)
            mainModelEntity = anatomyModel
            updateModelRotation()
            rootEntity?.addChild(handle)
            print("Handle and model added to scene")
            
            if shouldPreserveOriginal {
                await processHierarchyPreservingMaterials(entity: anatomyModel, parentName: "")
            } else {
                await processHierarchy(entity: anatomyModel, parentName: "")
            }
            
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
    
    private func shouldPreserveOriginalMaterials(_ fileURL: URL) -> Bool {
        let fileName = fileURL.lastPathComponent.lowercased()
        // Check if this is a remeshed model that should preserve original materials
        let isRemeshed = fileName.contains("remesh") || fileName.contains("compressed") || fileName.contains("optimized") || fileName.contains("patient")
        
        print("[DEBUG] Model file: \(fileName)")
        print("[DEBUG] Should preserve original materials: \(isRemeshed)")
        
        return isRemeshed
    }
    
    private func calculateAppropriateScale(for entity: Entity) -> Float {
        // Calculate bounding box to determine appropriate scale
        var minBounds = SIMD3<Float>(Float.infinity, Float.infinity, Float.infinity)
        var maxBounds = SIMD3<Float>(-Float.infinity, -Float.infinity, -Float.infinity)
        
        calculateBounds(for: entity, minBounds: &minBounds, maxBounds: &maxBounds)
        
        let size = maxBounds - minBounds
        let maxDimension = max(size.x, size.y, size.z)
        
        // Target size of about 0.5 meters for anatomical models
        let targetSize: Float = 0.5
        let scale = targetSize / maxDimension
        
        print("[DEBUG] Model bounds: min=\(minBounds), max=\(maxBounds), size=\(size)")
        print("[DEBUG] Calculated scale: \(scale)")
        
        return max(0.1, min(scale, 5.0)) // Clamp between 0.1 and 5.0
    }
    
    private func calculateBounds(for entity: Entity, minBounds: inout SIMD3<Float>, maxBounds: inout SIMD3<Float>) {
        if let modelEntity = entity as? ModelEntity {
            if let mesh = modelEntity.model?.mesh {
                let bounds = mesh.bounds
                let transformedMin = entity.transform.matrix * SIMD4<Float>(bounds.min, 1)
                let transformedMax = entity.transform.matrix * SIMD4<Float>(bounds.max, 1)
                
                minBounds = min(minBounds, SIMD3<Float>(transformedMin.x, transformedMin.y, transformedMin.z))
                maxBounds = max(maxBounds, SIMD3<Float>(transformedMax.x, transformedMax.y, transformedMax.z))
            }
        }
        
        for child in entity.children {
            calculateBounds(for: child, minBounds: &minBounds, maxBounds: &maxBounds)
        }
    }
    
    private func processHierarchyPreservingMaterials(entity: Entity, parentName: String) async {
        let skipNames = ["Geom", "Materials", "Anatomy_Model_Root", "Collection"]
        if skipNames.contains(entity.name) {
            for child in entity.children {
                await processHierarchyPreservingMaterials(entity: child, parentName: parentName)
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
            
            // Don't override colors for remeshed models
            let category = getCategoryForOrgan(organName)
            let sceneObject = SceneObject(
                name: formatOrganName(organName),
                entity: entity,
                color: .systemGray, // Use neutral color for remeshed models
                category: category
            )
            await MainActor.run {
                sceneObjects.append(sceneObject)
                print("Appended sceneObject (preserved materials): \(sceneObject.name), visible: \(sceneObject.isVisible), category: \(sceneObject.category.rawValue)")
            }
        }
        for child in entity.children {
            await processHierarchyPreservingMaterials(entity: child, parentName: entity.name)
        }
    }
    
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
            } else if var material = modelEntity.model?.materials.first as? SimpleMaterial {
                material.color = color
                material.metallic = 0.0
                material.roughness = 0.7
                modelEntity.model?.materials = [material]
            } else if var material = modelEntity.model?.materials.first as? OcclusionMaterial {
                // For occlusion materials, create a new physically based material
                var newMaterial = PhysicallyBasedMaterial()
                newMaterial.baseColor = .init(tint: color)
                newMaterial.roughness = 0.7
                newMaterial.metallic = 0.0
                modelEntity.model?.materials = [newMaterial]
            } else {
                // Default fallback for unknown material types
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
    func updateModelRotation() {
        guard let model = mainModelEntity else { return }
        let qx = simd_quatf(angle: rotationX, axis: SIMD3<Float>(1, 0, 0))
        let qy = simd_quatf(angle: rotationY, axis: SIMD3<Float>(0, 1, 0))
        let qz = simd_quatf(angle: rotationZ, axis: SIMD3<Float>(0, 0, 1))
        model.transform.rotation = qx * qy * qz
    }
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
    // Debug helper
    func debugBundleContents() {
        print("=== Debugging Bundle Contents ===")
        if let resourcePath = Bundle.main.resourcePath {
            print("[DEBUG] Bundle resourcePath: \(resourcePath)")
            do {
                let items = try FileManager.default.contentsOfDirectory(atPath: resourcePath)
                print("[DEBUG] Bundle root contains \(items.count) items:")
                for item in items {
                    print("  - \(item)")
                    // Check if Models folder exists
                    if item == "Models" {
                        let modelsPath = (resourcePath as NSString).appendingPathComponent("Models")
                        if let modelContents = try? FileManager.default.contentsOfDirectory(atPath: modelsPath) {
                            print("    Models folder contains:")
                            for model in modelContents {
                                print("      - \(model)")
                            }
                        }
                    }
                }
                
                // Also check for USDZ files at root level
                let usdzFiles = items.filter { $0.hasSuffix(".usdz") }
                if !usdzFiles.isEmpty {
                    print("[DEBUG] USDZ files at root level:")
                    for file in usdzFiles {
                        print("  - \(file)")
                    }
                }
            } catch {
                print("[DEBUG] Error reading bundle contents: \(error)")
            }
        }
        print("=== End Bundle Debug ===")
    }
    // Shows only objects of the given category
    func showOnlyCategory(_ category: SceneObject.ObjectCategory) {
        for index in sceneObjects.indices {
            sceneObjects[index].isVisible = (sceneObjects[index].category == category)
            sceneObjects[index].entity?.isEnabled = sceneObjects[index].isVisible
        }
    }
}
