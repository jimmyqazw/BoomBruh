"""Phase G: bend every joint, measure the skin and render a contact sheet. Run after rig_build.py in the same namespace."""
Rx = lambda d: Matrix.Rotation(math.radians(d), 4, 'X'); Ry = lambda d: Matrix.Rotation(math.radians(d), 4, 'Y'); Rz = lambda d: Matrix.Rotation(math.radians(d), 4, 'Z')
def hinge(n, d):                                   # bend about the bone's own X
    arm_o.pose.bones[n].rotation_quaternion = Quaternion((1, 0, 0), math.radians(d)) 
def fwd(s, d): return Matrix.Rotation(math.radians(-d), 4, 'X')
POSES = {
    "rest": lambda: None,
    "head_yaw_45": lambda: world_pose("Head", Rz(45)),
    "head_nod_30": lambda: world_pose("Head", Rx(30)),
    "head_back_30": lambda: world_pose("Head", Rx(-30)),
    "arms_side_90": lambda: (world_pose("UpperArm_L", Ry(-58)), world_pose("UpperArm_R", Ry(58))),
    "arms_up_135": lambda: (world_pose("UpperArm_L", Ry(-100)), world_pose("UpperArm_R", Ry(100))),
    "arms_fwd_90": lambda: (world_pose("UpperArm_L", Rx(-80)), world_pose("UpperArm_R", Rx(-80))),
    "elbows_90": lambda: (hinge("LowerArm_L", 90), hinge("LowerArm_R", 90)),
    "legs_stride_35": lambda: (world_pose("Leg_L", Rx(-35)), world_pose("Leg_R", Rx(35))),
    "combo_punch": lambda: (world_pose("Body", Rz(-18)), world_pose("Head", Rz(20) @ Rx(8)), world_pose("UpperArm_L", Rx(-75)), hinge("LowerArm_L", 12),
                            world_pose("UpperArm_R", Rx(30)), hinge("LowerArm_R", 85), world_pose("Leg_L", Rx(-25)), world_pose("Leg_R", Rx(25))),
}
def skinned(o):
    e = o.evaluated_get(bpy.context.evaluated_depsgraph_get()); return np.array([v.co[:] for v in e.data.vertices])
ed = np.array([e.vertices[:] for e in me.edges]); tri = [(p.vertices[0], p.vertices[i], p.vertices[i + 1]) for p in me.polygons for i in range(1, len(p.vertices) - 1)]; tri = np.array(tri)
def vol(c): return float(np.einsum('ij,ij->i', c[tri[:, 0]], np.cross(c[tri[:, 1]], c[tri[:, 2]])).sum() / 6)
act = arm_o.animation_data.action; arm_o.animation_data.action = None
clear_pose(); bpy.context.view_layer.update(); r0 = skinned(body); l0 = np.linalg.norm(r0[ed[:, 0]] - r0[ed[:, 1]], axis=1); v0 = vol(r0)
eyes = [o for o in skin if o is not body and not o.name.startswith("Collar")]; e0 = {o.name: skinned(o) for o in eyes}
import os
s = bpy.context.scene; keepres = (s.render.resolution_x, s.render.resolution_y); s.render.resolution_x = s.render.resolution_y = 520; s.render.film_transparent = False
tiles = []; RESULT = {}
exec(open(ROOT + "compare.py").read().split("def refmask")[0])
for name, fn in POSES.items():
    clear_pose(); fn(); bpy.context.view_layer.update(); c = skinned(body); l = np.linalg.norm(c[ed[:, 0]] - c[ed[:, 1]], axis=1)
    ratio = l / l0; n0 = np.cross(c[tri[:, 1]] - c[tri[:, 0]], c[tri[:, 2]] - c[tri[:, 0]]); area = np.linalg.norm(n0, axis=1) / 2
    # rigid check: the face parts keep every distance
    rig_err = max(abs(np.linalg.norm(skinned(o) - skinned(o)[0], axis=1) - np.linalg.norm(e0[o.name] - e0[o.name][0], axis=1)).max() for o in eyes)
    RESULT[name] = dict(stretch_max=round(float(ratio.max()), 2), p99=round(float(np.percentile(ratio, 99)), 2), squash_min=round(float(ratio.min()), 2), volume=round(vol(c) / v0, 3), collapsed=int((area < 1e-7).sum()), face_rigid_mm=round(float(rig_err) * 1000, 4))
    print(name, RESULT[name])
    s.camera = bpy.data.objects["Camera_ThreeQuarter"]; s.render.filepath = ROOT + "renders/tmp_pose.png"; bpy.ops.render.render(write_still=True); tiles.append(px(s.render.filepath))
os.remove(ROOT + "renders/tmp_pose.png")
rows_ = [np.concatenate(tiles[i:i + 5], 1) for i in (0, 5)]; a = np.concatenate(rows_, 0); h, w = a.shape[:2]
im = bpy.data.images.new("sheet", w, h); im.pixels.foreach_set(a[::-1].astype(np.float32).ravel()); im.filepath_raw = ROOT + "renders/phase_g_poses.png"; im.file_format = "PNG"; im.save(); bpy.data.images.remove(im)
s.render.resolution_x, s.render.resolution_y = keepres; s.camera = bpy.data.objects["Camera_Front"]; s.render.filepath = "//renders/"
arm_o.animation_data.action = act; stand(); bpy.context.view_layer.update()
