class_name MissionItem
extends RefCounted
## Simple meshes for mission things (add-story-pack): the bone and a package. Built in code, so a
## story pack names a model and ships no mesh. (The dog is an Animal: the Quaternius pug.)


static func make(model: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Item_%s" % model
	match model:
		"bone":
			var mat := _mat(Color(0.93, 0.9, 0.8))
			root.add_child(_part(_cyl(0.035, 0.32), mat, Vector3.ZERO, Vector3(0, 0, PI / 2)))
			for x in [-0.17, 0.17]:
				for z in [-0.035, 0.035]:
					root.add_child(_part(_sphere(0.05), mat, Vector3(x, 0, z)))
		"package":
			var box := BoxMesh.new()
			box.size = Vector3(0.35, 0.25, 0.3)
			root.add_child(_part(box, _mat(Color(0.6, 0.45, 0.28)), Vector3.ZERO))
	return root


static func _part(mesh: Mesh, mat: Material, at: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.rotation = rot
	return mi


static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	return m


static func _cyl(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 10
	return c


static func _sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 12
	s.rings = 6
	return s
