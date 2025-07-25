import RealityKit
import simd

/// Represents a plane in 3D space.
struct SlicingPlane {
    var point: SIMD3<Float>
    var normal: SIMD3<Float>
    
    func signedDistance(to p: SIMD3<Float>) -> Float {
        return simd_dot(p - point, normal)
    }
}

/// Slices a ModelEntity's mesh by a plane, returning a new ModelEntity with the cut applied.
/// This implementation includes triangle splitting, capping, and normal calculation.
func sliceModelEntity(_ entity: ModelEntity, by plane: SlicingPlane) -> ModelEntity? {
    guard let mesh = entity.model?.mesh else { return nil }
    guard let positions = mesh.positions, let indices = mesh.indices else { return nil }
    let normals = mesh.normals ?? Array(repeating: SIMD3<Float>(0, 1, 0), count: positions.count)
    
    // Store new mesh data
    var newPositions: [SIMD3<Float>] = []
    var newNormals: [SIMD3<Float>] = []
    var newIndices: [UInt32] = []
    var capEdges: [(SIMD3<Float>, SIMD3<Float>)] = []
    var vertexMap: [Int: UInt32] = [:] // old index -> new index
    
    // Helper to add a vertex and return its new index
    func addVertex(_ pos: SIMD3<Float>, _ norm: SIMD3<Float>) -> UInt32 {
        newPositions.append(pos)
        newNormals.append(norm)
        return UInt32(newPositions.count - 1)
    }
    
    // Process each triangle
    for i in stride(from: 0, to: indices.count, by: 3) {
        let idx = [indices[i], indices[i+1], indices[i+2]].map { Int($0) }
        let v = idx.map { positions[$0] }
        let n = idx.map { normals[$0] }
        let d = v.map { plane.signedDistance(to: $0) }
        let side = d.map { $0 <= 0 }
        let countKeep = side.filter { $0 }.count
        
        if countKeep == 3 {
            // All on keep side: keep triangle
            let mapped = idx.map { vertexMap[$0] ?? addVertex(v[$0-idx[0]], n[$0-idx[0]]) }
            for vi in idx { vertexMap[vi] = mapped[vi-idx[0]] }
            newIndices.append(contentsOf: mapped)
        } else if countKeep == 0 {
            // All on cut side: discard
            continue
        } else {
            // Triangle crosses the plane: split
            // Find the configuration (1 keep, 2 cut or 2 keep, 1 cut)
            var keep: [Int] = []
            var cut: [Int] = []
            for j in 0..<3 { if side[j] { keep.append(j) } else { cut.append(j) } }
            if keep.count == 1 {
                // One keep, two cut: create one triangle
                let a = keep[0], b = cut[0], c = cut[1]
                let ab = intersect(v[a], v[b], d[a], d[b])
                let ac = intersect(v[a], v[c], d[a], d[c])
                let nab = simd_normalize(n[a] + n[b])
                let nac = simd_normalize(n[a] + n[c])
                let ia = vertexMap[idx[a]] ?? addVertex(v[a], n[a])
                let iab = addVertex(ab, nab)
                let iac = addVertex(ac, nac)
                newIndices.append(contentsOf: [ia, iab, iac])
                capEdges.append((ab, ac))
            } else if keep.count == 2 {
                // Two keep, one cut: create two triangles
                let a = keep[0], b = keep[1], c = cut[0]
                let ac = intersect(v[a], v[c], d[a], d[c])
                let bc = intersect(v[b], v[c], d[b], d[c])
                let nac = simd_normalize(n[a] + n[c])
                let nbc = simd_normalize(n[b] + n[c])
                let ia = vertexMap[idx[a]] ?? addVertex(v[a], n[a])
                let ib = vertexMap[idx[b]] ?? addVertex(v[b], n[b])
                let iac = addVertex(ac, nac)
                let ibc = addVertex(bc, nbc)
                newIndices.append(contentsOf: [ia, ib, iac])
                newIndices.append(contentsOf: [ib, ibc, iac])
                capEdges.append((ac, bc))
            }
        }
    }
    
    // Cap the open surface
    let capLoops = buildCapLoops(from: capEdges)
    for loop in capLoops {
        let center = loop.reduce(SIMD3<Float>(0,0,0), +) / Float(loop.count)
        let centerIdx = addVertex(center, plane.normal)
        for i in 0..<loop.count {
            let v0 = loop[i]
            let v1 = loop[(i+1)%loop.count]
            let i0 = addVertex(v0, plane.normal)
            let i1 = addVertex(v1, plane.normal)
            newIndices.append(contentsOf: [centerIdx, i0, i1])
        }
    }
    
    // Build new mesh
    var meshDesc = MeshDescriptor()
    meshDesc.positions = .init(newPositions)
    meshDesc.normals = .init(newNormals)
    meshDesc.primitives = .triangles(newIndices)
    let newMesh = try? MeshResource.generate(from: [meshDesc])
    let newEntity = ModelEntity(mesh: newMesh!, materials: entity.model?.materials ?? [])
    newEntity.transform = entity.transform
    return newEntity
}

// Helper: Find intersection point between edge (v0, v1) and the plane
private func intersect(_ v0: SIMD3<Float>, _ v1: SIMD3<Float>, _ d0: Float, _ d1: Float) -> SIMD3<Float> {
    let t = d0 / (d0 - d1)
    return v0 + t * (v1 - v0)
}

// Helper: Build cap loops from edge pairs
private func buildCapLoops(from edges: [(SIMD3<Float>, SIMD3<Float>)]) -> [[SIMD3<Float>]] {
    var unused = edges
    var loops: [[SIMD3<Float>]] = []
    while !unused.isEmpty {
        var loop: [SIMD3<Float>] = [unused.removeFirst().0]
        var current = loop[0]
        while let idx = unused.firstIndex(where: { simd_distance($0.0, current) < 1e-4 }) {
            let next = unused.remove(at: idx).1
            if simd_distance(next, loop[0]) < 1e-4 { break }
            loop.append(next)
            current = next
        }
        if loop.count > 2 { loops.append(loop) }
    }
    return loops
} 