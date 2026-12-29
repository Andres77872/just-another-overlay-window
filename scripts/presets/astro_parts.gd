extends RefCounted

## Flight recorder robot. Dimensions are metres in the VRM rest pose. Keep
## the articulated cuffs, screens and battery attached to the moving bones.
## Each colour is batched into a single indexed surface.
const FINISHES := {
	"BodyMToon":"#3a9ceb","VisorMToon":"#182340","TrimMToon":"#ffab38",
	"Porcelain":"#e7f1ff","Seaglass":"#64fbe1","Coral":"#ff6264"
}
var shells := {}
var front := 1.0
var model: Skeleton3D

func _panel(material: String, bone: String, x: float, y: float, z: float,
		rx: float, ry: float, rz: float, bevel: float) -> void:
	shells[material].append([model.find_bone(bone),Vector3(x,y,z*front),Vector3(rx,ry,rz),bevel])

func build(skeleton: Skeleton3D, forward: float) -> ArrayMesh:
	front = forward
	model = skeleton
	for finish in FINISHES:
		shells[finish] = []
	_panel("VisorMToon","Spine",0,.687,0,.112,.12,.086,.052)
	_panel("VisorMToon","Neck",0,1.002,0,.072,.084,.068,.043)
	_panel("BodyMToon","Hips",0,.564,0,.147,.094,.106,.067)
	_panel("TrimMToon","Hips",0,.594,.011,.15,.025,.112,.049)
	_panel("Porcelain","Chest",0,.825,.003,.169,.156,.126,.083)
	_panel("BodyMToon","Chest",0,.825,-.127,.132,.135,.066,.041)
	_panel("VisorMToon","Chest",0,.824,.127,.117,.068,.016,.032)
	_panel("TrimMToon","Chest",0,.825,.145,.052,.049,.012,.047)
	_panel("Porcelain","Chest",0,.826,.157,.015,.030,.004,.009)
	_panel("Porcelain","Chest",0,.826,.157,.030,.014,.004,.009)
	for row in 3:
		_panel("Seaglass","Chest",-.044+row*.044,.856,-.194,.012,.025,.006,.006)
		_panel("VisorMToon","Chest",0,.817+row*.03,-.196,.076,.006,.005,.006)
	# A recessed dark glass face, turquoise gasket and two cheeks.
	_panel("BodyMToon","Head",0,1.222,0,.253,.19,.177,.108)
	_panel("Porcelain","Head",0,1.22,.111,.237,.17,.071,.089)
	_panel("Seaglass","Head",0,1.217,.156,.217,.147,.036,.076)
	_panel("VisorMToon","Head",0,1.217,.168,.211,.141,.035,.072)
	_panel("TrimMToon","Head",0,1.377,.116,.052,.024,.043,.015)
	_panel("VisorMToon","Head",0,1.24,-.161,.143,.089,.025,.044)
	for i in 4:
		_panel("BodyMToon","Head",0,1.201+i*.023,-.186,.105,.006,.006,.005)
	_panel("VisorMToon","Head",0,1.403,0,.073,.033,.073,.03)
	_panel("TrimMToon","Head",0,1.431,0,.044,.019,.044,.016)
	_panel("VisorMToon","AntennaRoot",0,1.461,0,.018,.095,.018,.012)
	_panel("TrimMToon","AntennaTip",0,1.551,0,.067,.067,.067,.067)
	_panel("Porcelain","AntennaTip",.02,1.576,.053,.019,.017,.014,.014)
	for d: int in [-1,1]:
		var side := "Left" if d==1 else "Right"
		_panel("VisorMToon","Head",.249*d,1.2,0,.037,.094,.089,.036)
		_panel("TrimMToon","Head",.276*d,1.2,0,.025,.073,.069,.064)
		_panel("Seaglass","Head",.301*d,1.2,0,.007,.034,.036,.036)
		_panel("Coral","Head",.137*d,1.174,.204,.022,.009,.005,.007)
		_panel("VisorMToon",side+"UpperArm",.188*d,.97,0,.070,.071,.073,.071)
		_panel("BodyMToon",side+"UpperArm",.272*d,.97,0,.085,.063,.065,.040)
		_panel("VisorMToon",side+"LowerArm",.383*d,.97,0,.064,.051,.052,.051)
		_panel("Porcelain",side+"LowerArm",.457*d,.97,0,.079,.065,.068,.035)
		_panel("TrimMToon",side+"LowerArm",.506*d,.97,0,.019,.067,.069,.018)
		_panel("VisorMToon",side+"Hand",.563*d,.97,0,.056,.047,.053,.039)
		for i in 3:
			_panel("BodyMToon",side+"Hand",.608*d,.965,.035*(i-1),.042,.036,.017,.016)
		_panel("TrimMToon",side+"Hand",.572*d,1.005,.05,.036,.028,.025,.025)
		_panel("VisorMToon",side+"UpperLeg",.10*d,.408,0,.057,.113,.057,.052)
		_panel("Porcelain",side+"UpperLeg",.10*d,.394,0,.071,.071,.072,.032)
		_panel("VisorMToon",side+"LowerLeg",.10*d,.264,0,.066,.069,.068,.064)
		_panel("TrimMToon",side+"LowerLeg",.10*d,.269,.058,.041,.035,.021,.035)
		_panel("BodyMToon",side+"LowerLeg",.10*d,.171,0,.072,.092,.075,.042)
		_panel("Seaglass",side+"LowerLeg",.10*d,.166,.074,.035,.012,.006,.008)
		_panel("VisorMToon",side+"Foot",.10*d,.025,.046,.09,.025,.122,.035)
		_panel("Porcelain",side+"Foot",.10*d,.068,.042,.087,.048,.117,.042)
		_panel("TrimMToon",side+"Foot",.10*d,.062,.148,.061,.018,.014,.012)
	var mesh := ArrayMesh.new()
	for finish in FINISHES:
		_surface(mesh,finish)
	return mesh

func _surface(mesh: ArrayMesh, finish: String) -> void:
	var xyz := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var joints := PackedInt32Array()
	var weights := PackedFloat32Array()
	var steps := [-1.0,-.5,0.0,0.0,.5,1.0]
	for part in shells[finish]:
		var center: Vector3 = part[1]
		var extent: Vector3 = part[2]
		var bevel := (extent*.97).min(Vector3.ONE*float(part[3]))
		var inner := extent-bevel
		# The six faces meet along matching samples on the same elliptical
		# corner. Analytical normals keep the small helmet highlights smooth.
		for normal: Vector3 in [Vector3.UP,Vector3.DOWN,Vector3.RIGHT,Vector3.LEFT,Vector3.BACK,Vector3.FORWARD]:
			var u := Vector3.UP if normal.y==0 else Vector3.RIGHT
			var v := normal.cross(u)
			var start := xyz.size()
			for row in 6:
				for col in 6:
					var offset := u*float(steps[col])+v*float(steps[row])+normal
					var quadrant := u*(-1 if col<3 else 1)+v*(-1 if row<3 else 1)+normal
					var radius := offset.normalized()
					xyz.append(center+quadrant*inner+radius*bevel)
					normals.append((radius/bevel).normalized())
					joints.append_array(PackedInt32Array([part[0],0,0,0]))
					weights.append_array(PackedFloat32Array([1,0,0,0]))
					if row and col:
						var n := start+row*6+col
						indices.append_array(PackedInt32Array([n-7,n,n-6,n-7,n-1,n]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = xyz
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_BONES] = joints
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var mat := StandardMaterial3D.new()
	mat.resource_name = finish
	mat.albedo_color = Color(FINISHES[finish])
	mesh.surface_set_material(mesh.get_surface_count()-1,mat)
