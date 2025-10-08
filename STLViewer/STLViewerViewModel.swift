import Foundation
import SwiftUI
import RealityKit
import Combine
import Metal
import CoreGraphics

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

struct CuttingPlaneDescriptor: Identifiable {
    let id: UUID
    var name: String
    var color: UIColor
    var isEnabled: Bool
}

struct CuttingPlaneComponent: Component {
    let id: UUID
}

private struct PlaneShaderPayload {
    let id: UUID
    let color: SIMD3<Float>
    let equation: simd_float4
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
    @Published var cuttingPlanes: [CuttingPlaneDescriptor] = []
    @Published var selectedCuttingPlaneID: UUID?
    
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
    private let maxCuttingPlanes = 4
    private var cuttingPlaneEntities: [UUID: ModelEntity] = [:]
    private var planeContainer = Entity()
    #if !os(visionOS)
    private var cuttingSurfaceShader: CustomMaterial.SurfaceShader?
    private var metalDevice: MTLDevice? = MTLCreateSystemDefaultDevice()
    private var planeTextureResource: TextureResource?
    private var planeTexture: CustomMaterial.Texture?
    private var originalMaterialsCache: [ObjectIdentifier: [RealityKit.Material]] = [:]
    private var planeDataBuffer: [Float]
    private let planeTextureDimensions: (width: Int, height: Int)
    private let crossSectionThickness: Float = 0.004
    #else
    private var originalMaterialsCache: [ObjectIdentifier: [RealityKit.Material]] = [:]
    #endif
    private var planeColorIndex: Int = 0
    private let planeColorPalette: [UIColor] = [
        .systemPink,
        .systemTeal,
        .systemPurple,
        .systemOrange,
        .systemYellow
    ]

    init() {
        #if !os(visionOS)
        planeTextureDimensions = (width: maxCuttingPlanes, height: 2)
        planeDataBuffer = Array(repeating: 0, count: planeTextureDimensions.width * planeTextureDimensions.height * 4)
        #endif
        CuttingPlaneComponent.registerComponent()
    }

    func setupContent(_ content: RealityViewContent) async {
        rootEntity = Entity()
        rootEntity!.position = [0, 1.5, -2]
        planeContainer.removeFromParent()
        rootEntity?.addChild(planeContainer)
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
            if child === planeContainer { return }
            if child.components[ModelComponent.self] != nil || child.children.contains(where: { $0.components[ModelComponent.self] != nil }) {
                child.removeFromParent()
            }
        }
        sceneObjects.removeAll()
        mainModelEntity = nil
        selectedObjectID = nil
        originalMaterialsCache.removeAll()
        #if !os(visionOS)
        planeTexture = nil
        planeTextureResource = nil
        #endif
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
            updateCuttingPlaneMaterials()
            cuttingPlaneEntities.values.forEach { plane in
                positionPlaneEntity(plane)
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
                material.color = .init(tint: color)
                material.metallic = 0.0
                material.roughness = 0.7
                modelEntity.model?.materials = [material]
            } else if modelEntity.model?.materials.first is OcclusionMaterial {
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
        updateCuttingPlaneMaterials()
    }
    func updateModelRotation() {
        guard let model = mainModelEntity else { return }
        let qx = simd_quatf(angle: rotationX, axis: SIMD3<Float>(1, 0, 0))
        let qy = simd_quatf(angle: rotationY, axis: SIMD3<Float>(0, 1, 0))
        let qz = simd_quatf(angle: rotationZ, axis: SIMD3<Float>(0, 0, 1))
        model.transform.rotation = qx * qy * qz
        updateCuttingPlaneMaterials()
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

    // MARK: - Cutting Plane Controls

    func addCuttingPlane() {
        guard cuttingPlanes.count < maxCuttingPlanes else { return }
        guard let root = rootEntity else { return }

        ensureCuttingSurfaceShader()
        #if !os(visionOS)
        guard cuttingSurfaceShader != nil else {
            print("[CuttingPlane] Surface shader unavailable")
            return
        }
        #endif

        let planeID = UUID()
        let color = nextPlaneColor()
        let descriptor = CuttingPlaneDescriptor(
            id: planeID,
            name: "Plane \(cuttingPlanes.count + 1)",
            color: color,
            isEnabled: true
        )

        let planeEntity = makePlaneEntity(color: color, planeID: planeID)
        positionPlaneEntity(planeEntity)
        cuttingPlaneEntities[planeID] = planeEntity
        planeContainer.addChild(planeEntity)
        if planeContainer.parent == nil {
            root.addChild(planeContainer)
        }

        cuttingPlanes.append(descriptor)
        selectCuttingPlane(planeID)
        updateCuttingPlaneMaterials()
    }

    func removeCuttingPlane(_ planeID: UUID) {
        guard let index = cuttingPlanes.firstIndex(where: { $0.id == planeID }) else { return }
        if let entity = cuttingPlaneEntities[planeID] {
            entity.removeFromParent()
            cuttingPlaneEntities.removeValue(forKey: planeID)
        }
        cuttingPlanes.remove(at: index)
        if selectedCuttingPlaneID == planeID {
            selectCuttingPlane(cuttingPlanes.last?.id)
        } else {
            updatePlaneSelectionVisuals()
        }
        updateCuttingPlaneMaterials()
    }

    func toggleCuttingPlane(_ planeID: UUID) {
        guard let index = cuttingPlanes.firstIndex(where: { $0.id == planeID }) else { return }
        cuttingPlanes[index].isEnabled.toggle()
        updateCuttingPlaneMaterials()
    }

    func setCuttingPlane(_ planeID: UUID, enabled: Bool) {
        guard let index = cuttingPlanes.firstIndex(where: { $0.id == planeID }) else { return }
        guard cuttingPlanes[index].isEnabled != enabled else { return }
        cuttingPlanes[index].isEnabled = enabled
        updateCuttingPlaneMaterials()
    }

    func selectCuttingPlane(_ planeID: UUID?) {
        selectedCuttingPlaneID = planeID
        updatePlaneSelectionVisuals()
    }

    func updateCuttingPlaneTransform(id: UUID) {
        guard cuttingPlanes.contains(where: { $0.id == id }) else { return }
        updateCuttingPlaneMaterials()
    }

    #if !os(visionOS)
    private func ensureCuttingSurfaceShader() {
        guard cuttingSurfaceShader == nil else { return }
        guard let device = metalDevice ?? MTLCreateSystemDefaultDevice() else {
            print("[CuttingPlane] Unable to access Metal device")
            return
        }
        metalDevice = device
        do {
            let library = try device.makeDefaultLibrary(bundle: .main)
            cuttingSurfaceShader = try CustomMaterial.SurfaceShader(named: "cuttingPlaneSurfaceShader", in: library)
        } catch {
            print("[CuttingPlane] Failed to load shader: \(error)")
        }
    }
    #else
    private func ensureCuttingSurfaceShader() { }
    #endif

    private func makePlaneEntity(color: UIColor, planeID: UUID) -> ModelEntity {
        let planeMesh = MeshResource.generatePlane(width: 0.6, depth: 0.6)
        var surface = SimpleMaterial(color: color.withAlphaComponent(0.25), isMetallic: false)
        surface.roughness = 0.2
        let plane = ModelEntity(mesh: planeMesh, materials: [surface])
        plane.name = "CuttingPlane_\(planeID.uuidString)"
        plane.generateCollisionShapes(recursive: true)
        plane.components[InputTargetComponent.self] = InputTargetComponent()
        plane.components[HoverEffectComponent.self] = HoverEffectComponent()
        plane.components[CuttingPlaneComponent.self] = CuttingPlaneComponent(id: planeID)

        let normalIndicator = ModelEntity(mesh: .generateCylinder(height: 0.3, radius: 0.006))
        normalIndicator.position = [0, 0.15, 0]
        normalIndicator.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        normalIndicator.model?.materials = [SimpleMaterial(color: color, isMetallic: false)]
        plane.addChild(normalIndicator)

        return plane
    }

    private func positionPlaneEntity(_ plane: ModelEntity) {
        guard let model = mainModelEntity else {
            plane.position = [0, 0, 0]
            return
        }

        var minBounds = SIMD3<Float>(repeating: .infinity)
        var maxBounds = SIMD3<Float>(repeating: -.infinity)
        calculateBounds(for: model, minBounds: &minBounds, maxBounds: &maxBounds)
        let center = (minBounds + maxBounds) * 0.5
        let extent = maxBounds - minBounds
        let largestDimension = max(extent.x, max(extent.y, extent.z))
        let worldCenter = model.convert(position: center, to: planeContainer)
        plane.position = worldCenter
        let uniformScale = largestDimension > 0 ? largestDimension : 1.0
        plane.scale = SIMD3<Float>(repeating: uniformScale)
    }

    private func nextPlaneColor() -> UIColor {
        let color = planeColorPalette[planeColorIndex % planeColorPalette.count]
        planeColorIndex += 1
        return color
    }

    #if !os(visionOS)
    private func updateCuttingPlaneMaterials() {
        guard let model = mainModelEntity else { return }
        ensureCuttingSurfaceShader()
        guard let shader = cuttingSurfaceShader else { return }

        let planePayload = activePlanePayloads()
        let planeCount = min(planePayload.count, maxCuttingPlanes)

        if planeCount == 0 {
            planeTexture = nil
            planeTextureResource = nil
            restoreOriginalMaterials(from: model)
            return
        }

        if let texture = buildPlaneTexture(from: planePayload) {
            planeTexture = texture
        }

        let customParameters = SIMD4<Float>(Float(planeCount), crossSectionThickness, 0, 0)
        applyCuttingMaterialRecursively(entity: model,
                                        planeCount: planeCount,
                                        customValue: customParameters,
                                        shader: shader)
    }
    #else
    private func updateCuttingPlaneMaterials() { }
    #endif

    private func activePlanePayloads() -> [PlaneShaderPayload] {
        cuttingPlanes.compactMap { descriptor in
            guard descriptor.isEnabled,
                  let planeEntity = cuttingPlaneEntities[descriptor.id],
                  let planeEquation = computePlaneEquation(for: planeEntity) else { return nil }
            let color = colorComponents(descriptor.color)
            return PlaneShaderPayload(id: descriptor.id,
                                      color: color,
                                      equation: planeEquation)
        }
    }

    private func computePlaneEquation(for planeEntity: Entity) -> simd_float4? {
        guard let model = mainModelEntity else { return nil }
        let localPoint = planeEntity.convert(position: .zero, to: model)
        let localNormal = planeEntity.convert(direction: SIMD3<Float>(0, 1, 0), to: model)
        let norm = simd_length(localNormal)
        guard norm > 0 else { return nil }
        let normalizedNormal = localNormal / norm
        let distance = -simd_dot(normalizedNormal, localPoint)
        return simd_float4(normalizedNormal, distance)
    }

    #if !os(visionOS)
    private func buildPlaneTexture(from payloads: [PlaneShaderPayload]) -> CustomMaterial.Texture? {
        let width = planeTextureDimensions.width
        let height = planeTextureDimensions.height
        let totalCount = width * height * 4
        if planeDataBuffer.count != totalCount {
            planeDataBuffer = Array(repeating: 0, count: totalCount)
        } else {
            for index in planeDataBuffer.indices {
                planeDataBuffer[index] = 0
            }
        }

        for (index, payload) in payloads.enumerated() where index < maxCuttingPlanes {
            let base = index * 4
            planeDataBuffer[base + 0] = payload.equation.x
            planeDataBuffer[base + 1] = payload.equation.y
            planeDataBuffer[base + 2] = payload.equation.z
            planeDataBuffer[base + 3] = payload.equation.w

            let colorRowOffset = width * 4 + index * 4
            planeDataBuffer[colorRowOffset + 0] = payload.color.x
            planeDataBuffer[colorRowOffset + 1] = payload.color.y
            planeDataBuffer[colorRowOffset + 2] = payload.color.z
            planeDataBuffer[colorRowOffset + 3] = 1.0
        }

        guard let image = makeFloatImage(from: planeDataBuffer,
                                         width: width,
                                         height: height) else { return nil }

        do {
            let options = TextureResource.CreateOptions(semantic: nil, mipmapsMode: .none)
            let resource = try TextureResource.generate(from: image, options: options)
            planeTextureResource = resource
            return CustomMaterial.Texture(resource)
        } catch {
            print("[CuttingPlane] Failed to create texture: \(error)")
            return nil
        }
    }

    private func applyCuttingMaterialRecursively(entity: Entity,
                                                  planeCount: Int,
                                                  customValue: SIMD4<Float>,
                                                  shader: CustomMaterial.SurfaceShader) {
        if let model = entity as? ModelEntity {
            var component = model.model
            if planeCount == 0 {
                if let cached = originalMaterialsCache.removeValue(forKey: ObjectIdentifier(model)) {
                    component?.materials = cached
                    model.model = component
                }
            } else {
                if originalMaterialsCache[ObjectIdentifier(model)] == nil {
                    if let existingMaterials = component?.materials {
                        originalMaterialsCache[ObjectIdentifier(model)] = existingMaterials
                    }
                }
                if var materials = component?.materials {
                    materials = materials.map { base in
                        buildCuttingMaterial(from: base,
                                             shader: shader,
                                             customValue: customValue)
                    }
                    component?.materials = materials
                    model.model = component
                }
            }
        }
        for child in entity.children {
            applyCuttingMaterialRecursively(entity: child,
                                            planeCount: planeCount,
                                            customValue: customValue,
                                            shader: shader)
        }
    }

    private func buildCuttingMaterial(from base: RealityKit.Material,
                                       shader: CustomMaterial.SurfaceShader,
                                       customValue: SIMD4<Float>) -> RealityKit.Material {
        var material: CustomMaterial
        if var custom = base as? CustomMaterial {
            material = custom
        } else if let converted = CustomMaterial(surfaceShader: shader, lightingModel: .lit) {
            material = converted
            copyMaterialAttributes(from: base, to: &material)
        } else {
            return base
        }

        if let texture = planeTexture {
            material.custom.texture = texture
        }
        material.custom.value = customValue
        return material
    }

    private func copyMaterialAttributes(from base: RealityKit.Material, to custom: inout CustomMaterial) {
        if let pbr = base as? PhysicallyBasedMaterial {
            custom.baseColor.tint = pbr.baseColor.tint
            if let resource = pbr.baseColor.texture?.resource {
                custom.baseColor.texture = CustomMaterial.Texture(resource)
            }
            custom.roughness.scale = pbr.roughness.scale
            if let roughResource = pbr.roughness.texture?.resource {
                custom.roughness.texture = CustomMaterial.Texture(roughResource)
            } else {
                custom.roughness.texture = nil
            }
            custom.metallic.scale = pbr.metallic.scale
            if let metallicResource = pbr.metallic.texture?.resource {
                custom.metallic.texture = CustomMaterial.Texture(metallicResource)
            } else {
                custom.metallic.texture = nil
            }
            if let emissiveResource = pbr.emissiveColor.texture?.resource {
                custom.emissiveColor.texture = CustomMaterial.Texture(emissiveResource)
            }
            custom.emissiveColor.color = pbr.emissiveColor.color
        } else if let simple = base as? SimpleMaterial {
            custom.baseColor.tint = simple.color.tint
            if let resource = simple.color.texture?.resource {
                custom.baseColor.texture = CustomMaterial.Texture(resource)
            }
            custom.roughness.scale = simple.roughness
            custom.metallic.scale = simple.metallic
        } else if let unlit = base as? UnlitMaterial {
            custom.baseColor.tint = unlit.color.tint
            if let resource = unlit.color.texture?.resource {
                custom.baseColor.texture = CustomMaterial.Texture(resource)
            }
        }
    }

    private func restoreOriginalMaterials(from entity: Entity) {
        if let model = entity as? ModelEntity,
           let cached = originalMaterialsCache.removeValue(forKey: ObjectIdentifier(model)) {
            var component = model.model
            component?.materials = cached
            model.model = component
        }
        for child in entity.children {
            restoreOriginalMaterials(from: child)
        }
    }

    private func makeFloatImage(from floats: [Float], width: Int, height: Int) -> CGImage? {
        let expectedCount = width * height * 4
        guard floats.count >= expectedCount else { return nil }
        let byteCount = expectedCount * MemoryLayout<Float>.size

        let providerData = floats.withUnsafeBufferPointer { buffer -> NSData? in
            guard let base = buffer.baseAddress else { return nil }
            return NSData(bytes: base, length: byteCount)
        }

        guard let cfData = providerData,
              let provider = CGDataProvider(data: cfData) else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            .union(.byteOrder32Little)
            .union(.floatComponents)

        return CGImage(width: width,
                       height: height,
                       bitsPerComponent: 32,
                       bitsPerPixel: 128,
                       bytesPerRow: width * MemoryLayout<Float>.size * 4,
                       space: colorSpace,
                       bitmapInfo: bitmapInfo,
                       provider: provider,
                       decode: nil,
                       shouldInterpolate: false,
                       intent: .defaultIntent)
    }
    #endif

    private func colorComponents(_ color: UIColor) -> SIMD3<Float> {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return SIMD3<Float>(Float(r), Float(g), Float(b))
    }

    func cuttingPlaneID(for entity: Entity) -> UUID? {
        if let component = entity.components[CuttingPlaneComponent.self] {
            return component.id
        }
        var parent = entity.parent
        while let current = parent {
            if let component = current.components[CuttingPlaneComponent.self] {
                return component.id
            }
            parent = current.parent
        }
        return nil
    }

    var canAddCuttingPlane: Bool {
        cuttingPlanes.count < maxCuttingPlanes
    }

    private func updatePlaneSelectionVisuals() {
        for descriptor in cuttingPlanes {
            guard let planeEntity = cuttingPlaneEntities[descriptor.id],
                  var component = planeEntity.model else { continue }
            guard !component.materials.isEmpty else { continue }
            if var material = component.materials[0] as? SimpleMaterial {
                let alpha: CGFloat = descriptor.id == selectedCuttingPlaneID ? 0.35 : 0.2
                material.color = .init(tint: descriptor.color.withAlphaComponent(alpha))
                component.materials[0] = material
                planeEntity.model = component
            }
        }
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

