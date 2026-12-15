module gltf_writer_test @test;

import std::io;
import std::io::file;
import std::core;
import std::math;
import std::math::matrix;
import std::math::vector;
import std::collections::list;
import std::collections::object;
import std::core::mem;
import std::encoding::json;
import gltf;

// Every test writes a file and reads it back with this library's own parser:
// the writer is only correct if what it produces is something the reader
// already knew how to handle.

const float EPSILON = 0.0001;

// A macro, not a function: every fn in an @test module is collected as a test.
macro bool near(float a, float b) => math::abs(a - b) < EPSILON;

macro bool is_set(Vec3 value) => value.x != 0 || value.y != 0 || value.z != 0;

macro usz count_of(String haystack, String needle) {
    usz found = 0;
    usz at = 0;
    while (at + needle.len <= haystack.len) {
        if (haystack[at:needle.len] == needle) {
            found++;
            at += needle.len;
            continue;
        }
        at++;
    }
    return found;
}

fn void test_write_triangle() {
    Vec3[3] positions = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };
    Vec3[3] normals = { { 0, 0, 1 }, { 0, 0, 1 }, { 0, 0, 1 } };
    uint[3] indices = { 0, 1, 2 };

    GltfBuilder builder = gltf::builder();
    defer builder.free();

    WriteAttribute[2] attributes = {
        { .name = "POSITION", .accessor = builder.add_positions(positions[..]) },
        { .name = "NORMAL", .accessor = builder.add_vec3(normals[..]) },
    };

    uint mesh = builder.add_mesh("Triangle");
    builder.add_primitive(mesh, attributes[..], indices: (int)builder.add_indices(indices[..]));
    builder.add_root(builder.add_node("Triangle", mesh: (int)mesh));

    builder.save_glb("test/out_triangle.glb")!!;
    defer (void)file::delete("test/out_triangle.glb");

    GltfStream stream = gltf::open("test/out_triangle.glb")!!;
    defer stream.close();
    stream.load_all_buffers()!!;

    assert(stream.gltf.meshes.len() == 1);
    assert(stream.gltf.meshes[0].name == "Triangle");
    assert(stream.gltf.nodes.len() == 1);
    assert(stream.gltf.scenes[0].nodes.len() == 1);

    Primitive primitive = stream.gltf.meshes[0].primitives[0];
    Accessor position_accessor = stream.gltf.accessors[primitive.attributes["POSITION"]!!];
    assert(position_accessor.count == 3);
    assert(position_accessor.type == AccessorType.VEC3);

    // Positions survive the trip bit for bit — they go through the binary
    // chunk, not through the JSON.
    for (uint i = 0; i < 3; i++) {
        Vec3 read = stream.@cast_buffer(position_accessor, i, Vec3);
        assert(read.x == positions[i].x && read.y == positions[i].y && read.z == positions[i].z);
    }

    // Bounds are required on POSITION, and must actually bound the data.
    assert(near(position_accessor.min[0], 0) && near(position_accessor.min[1], 0));
    assert(near(position_accessor.max[0], 1) && near(position_accessor.max[1], 1));

    Accessor index_accessor = stream.gltf.accessors[primitive.attributes["indices"]!!];
    assert(index_accessor.count == 3);
    assert(index_accessor.data_type == DataType.USHORT);
    for (uint i = 0; i < 3; i++) {
        assert(stream.@cast_buffer(index_accessor, i, ushort) == (ushort)indices[i]);
    }
}

fn void test_glb_container() {
    Vec3[3] positions = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };

    GltfBuilder builder = gltf::builder();
    defer builder.free();

    WriteAttribute[1] attributes = { { .name = "POSITION", .accessor = builder.add_positions(positions[..]) } };
    uint mesh = builder.add_mesh("T");
    builder.add_primitive(mesh, attributes[..]);
    builder.add_root(builder.add_node("T", mesh: (int)mesh));

    char[] data = builder.to_glb(mem)!!;
    defer free(data);

    assert(data[0] == 'g' && data[1] == 'l' && data[2] == 'T' && data[3] == 'F');

    uint version = (uint)data[4] | ((uint)data[5] << 8) | ((uint)data[6] << 16) | ((uint)data[7] << 24);
    uint total = (uint)data[8] | ((uint)data[9] << 8) | ((uint)data[10] << 16) | ((uint)data[11] << 24);
    assert(version == 2);
    assert(total == data.len);

    // Chunks are 4-byte aligned, which is what makes the binary readable in
    // place rather than needing a copy.
    uint json_length = (uint)data[12] | ((uint)data[13] << 8) | ((uint)data[14] << 16) | ((uint)data[15] << 24);
    assert(json_length % 4 == 0);
    assert(data[16] == 'J' && data[17] == 'S' && data[18] == 'O' && data[19] == 'N');

    sz bin_header = 20 + (sz)json_length;
    assert(data[bin_header + 4] == 'B' && data[bin_header + 5] == 'I' && data[bin_header + 6] == 'N');
}

fn void test_write_gltf_embedded() {
    Vec3[3] positions = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };

    GltfBuilder builder = gltf::builder();
    defer builder.free();

    WriteAttribute[1] attributes = { { .name = "POSITION", .accessor = builder.add_positions(positions[..]) } };
    uint mesh = builder.add_mesh("T");
    builder.add_primitive(mesh, attributes[..]);
    builder.add_root(builder.add_node("T", mesh: (int)mesh));

    builder.save_gltf("test/out_embedded.gltf")!!;
    defer (void)file::delete("test/out_embedded.gltf");

    GltfStream stream = gltf::open("test/out_embedded.gltf")!!;
    defer stream.close();
    stream.load_all_buffers()!!;

    Accessor accessor = stream.gltf.accessors[stream.gltf.meshes[0].primitives[0].attributes["POSITION"]!!];
    assert(accessor.count == 3);
    Vec3 read = stream.@cast_buffer(accessor, 1, Vec3);
    assert(read.x == 1.0 && read.y == 0.0);
}

// Float precision is the one thing the JSON path can lose: bounds are written
// as text. 9 significant digits round-trips a float exactly.
fn void test_float_precision() {
    Vec3[2] positions = { { 0.123456789, -1234.56789, 0.000001234 }, { 3.14159265, 2.71828182, 1.41421356 } };

    GltfBuilder builder = gltf::builder();
    defer builder.free();

    WriteAttribute[1] attributes = { { .name = "POSITION", .accessor = builder.add_positions(positions[..]) } };
    uint mesh = builder.add_mesh("P");
    builder.add_primitive(mesh, attributes[..]);
    builder.add_root(builder.add_node("P", mesh: (int)mesh));

    builder.save_glb("test/out_precision.glb")!!;
    defer (void)file::delete("test/out_precision.glb");

    GltfStream stream = gltf::open("test/out_precision.glb")!!;
    defer stream.close();

    Accessor accessor = stream.gltf.accessors[stream.gltf.meshes[0].primitives[0].attributes["POSITION"]!!];
    assert(accessor.min[0] == positions[0].x);
    assert(accessor.min[1] == positions[0].y);
    assert(accessor.max[0] == positions[1].x);
}

// --- Skinning ---

fn void test_sparsify_picks_strongest() {
    // One vertex, five bones. The two strongest are bone 3 (0.5) and bone 1
    // (0.3); the rest is a tail that gets dropped.
    float[5] dense = { 0.05, 0.3, 0.1, 0.5, 0.05 };

    SkinBinding binding = gltf::sparsify_weights(mem, dense[..], 1, 5, 2)!!;
    defer binding.free(mem);

    assert(binding.slots == 4); // rounded up to a full glTF set
    assert(binding.joints[0] == 3);
    assert(binding.joints[1] == 1);

    // The kept weights are rescaled to sum to 1 — 0.5 and 0.3 become 0.625
    // and 0.375 — because glTF blends by weight without normalising, and a
    // sum of 0.8 would pull the vertex 20% toward the origin.
    assert(near(binding.weights[0], 0.625));
    assert(near(binding.weights[1], 0.375));
    assert(near(binding.weights[0] + binding.weights[1], 1.0));
    assert(binding.weights[2] == 0 && binding.weights[3] == 0);
}

fn void test_sparsify_normalizes_every_vertex() {
    float[9] dense = {
        1.0, 0.0, 0.0,
        0.2, 0.2, 0.2,
        0.9, 0.05, 0.05,
    };

    SkinBinding binding = gltf::sparsify_weights(mem, dense[..], 3, 3, 4)!!;
    defer binding.free(mem);

    for (usz v = 0; v < 3; v++) {
        float total = 0;
        for (uint i = 0; i < 4; i++) total += binding.weights[v * 4 + i];
        assert(near(total, 1.0));
    }
}

// A vertex no bone reaches would otherwise get all-zero weights and collapse
// to the origin, which reads as a torn mesh. It is pinned to joint 0 instead.
fn void test_sparsify_unweighted_vertex() {
    float[3] dense = { 0.0, 0.0, 0.0 };

    SkinBinding binding = gltf::sparsify_weights(mem, dense[..], 1, 3, 4)!!;
    defer binding.free(mem);

    assert(binding.joints[0] == 0);
    assert(binding.weights[0] == 1.0);
}

fn void test_sparsify_rejects_bad_size() {
    float[5] dense = { 0, 0, 0, 0, 0 };
    // 2 vertices by 3 bones needs 6 weights, not 5.
    assert(@catch(gltf::sparsify_weights(mem, dense[..], 2, 3, 4)) == gltf::WEIGHT_SIZE_MISMATCH);
}

fn void test_inverse_bind_matrices() {
    Matrix4f translated = matrix::IDENTITY4;
    translated.m[12] = 2.0;
    translated.m[13] = 3.0;
    translated.m[14] = 4.0;

    Matrix4f[1] world = { translated };
    Matrix4f[] inverse = gltf::inverse_bind_matrices(mem, world[..]);
    defer free(inverse);

    // Inverting a pure translation negates it.
    assert(near(inverse[0].m[12], -2.0));
    assert(near(inverse[0].m[13], -3.0));
    assert(near(inverse[0].m[14], -4.0));
}

fn void test_write_skinned_glb() {
    // A quad, and a two-bone chain running up the Y axis through it.
    Vec3[4] positions = { { -1, 0, 0 }, { 1, 0, 0 }, { -1, 2, 0 }, { 1, 2, 0 } };
    Vec3[4] normals = { { 0, 0, 1 }, { 0, 0, 1 }, { 0, 0, 1 }, { 0, 0, 1 } };
    uint[6] indices = { 0, 1, 2, 1, 3, 2 };

    Bone[2] bones = {
        { .name = "root", .parent = -1, .position = { 0, 0, 0 } },
        { .name = "tip", .parent = 0, .position = { 0, 2, 0 } },
    };

    // The bottom two vertices belong to the root, the top two to the tip.
    float[8] weights = {
        1.0, 0.0,
        1.0, 0.0,
        0.0, 1.0,
        0.0, 1.0,
    };

    SkinnedMesh mesh = {
        .name = "Quad",
        .positions = positions[..],
        .normals = normals[..],
        .indices = indices[..],
        .bones = bones[..],
        .weights = weights[..],
    };

    gltf::write_skinned_glb("test/out_skinned.glb", mesh)!!;
    defer (void)file::delete("test/out_skinned.glb");

    GltfStream stream = gltf::open("test/out_skinned.glb")!!;
    defer stream.close();
    stream.load_all_buffers()!!;

    assert(stream.gltf.skins.len() == 1);
    Skin skin = stream.gltf.skins[0];
    assert(skin.joints.len() == 2);

    // The skeleton is a chain: the root joint owns the tip.
    Node root_joint = stream.gltf.nodes[skin.joints[0]];
    assert(root_joint.name == "root");
    assert(root_joint.children.len() == 1);
    assert(root_joint.children[0] == skin.joints[1]);

    // Joint translations are parent-relative, so the tip sits 2 above the root
    // rather than repeating its model-space position.
    Node tip_joint = stream.gltf.nodes[skin.joints[1]];
    assert(tip_joint.name == "tip");
    assert(near(tip_joint.translation.y, 2.0));

    // The mesh node carries the skin, and some node must, or nothing deforms.
    bool found_skinned_node = false;
    foreach (node : stream.gltf.nodes) {
        if (node.has_skin() && node.has_mesh()) found_skinned_node = true;
    }
    assert(found_skinned_node);

    Primitive primitive = stream.gltf.meshes[0].primitives[0];
    assert(primitive.attributes.has_key("JOINTS_0"));
    assert(primitive.attributes.has_key("WEIGHTS_0"));

    Accessor joints_accessor = stream.gltf.accessors[primitive.attributes["JOINTS_0"]!!];
    Accessor weights_accessor = stream.gltf.accessors[primitive.attributes["WEIGHTS_0"]!!];
    assert(joints_accessor.count == 4);
    assert(weights_accessor.count == 4);
    assert(joints_accessor.type == AccessorType.VEC4);
    assert(joints_accessor.data_type == DataType.CHAR); // two bones fit in a byte

    // Bottom vertices ride the root, top vertices ride the tip, each fully.
    char[4] bottom = stream.@cast_buffer(joints_accessor, 0, char[4]);
    Vec4 bottom_weights = stream.@cast_buffer(weights_accessor, 0, Vec4);
    assert(bottom[0] == 0);
    assert(near(bottom_weights.x, 1.0));

    char[4] top = stream.@cast_buffer(joints_accessor, 2, char[4]);
    Vec4 top_weights = stream.@cast_buffer(weights_accessor, 2, Vec4);
    assert(top[0] == 1);
    assert(near(top_weights.x, 1.0));

    // Inverse bind matrices undo each joint's bind-pose world transform.
    Accessor bind_accessor = stream.gltf.accessors[skin.inverseBindAccessor];
    assert(bind_accessor.count == 2);
    assert(bind_accessor.type == AccessorType.MAT4);

    Matrix4f tip_bind = stream.@cast_buffer(bind_accessor, 1, Matrix4f);
    assert(near(tip_bind.m[13], -2.0));
}

// A bone's direction has to survive the round trip, and it has to survive it
// without disturbing the bind pose. Those pull against each other: the moment a
// joint node carries a rotation, its children's translations are expressed in a
// rotated frame and its inverse bind matrix stops being a pure translation.
fn void test_skeleton_carries_bone_direction() {
    Vec3[3] positions = { { -1, 0, 0 }, { 1, 0, 0 }, { 0, 2, 0 } };
    uint[3] indices = { 0, 1, 2 };

    // A chain that turns two corners, so no two bones share a direction and a
    // frame mistake has nothing to cancel against.
    Bone[3] bones = {
        { .name = "root", .parent = -1, .position = { 0, 0, 0 }, .direction = { 0, 2, 0 } },
        { .name = "mid",  .parent =  0, .position = { 0, 2, 0 }, .direction = { 3, 0, 0 } },
        { .name = "tip",  .parent =  1, .position = { 3, 2, 0 }, .direction = { 0, 0, 1 } },
    };

    float[9] weights = { 1, 0, 0,  1, 0, 0,  0, 1, 0 };

    SkinnedMesh mesh = {
        .name = "Bent",
        .positions = positions[..],
        .indices = indices[..],
        .bones = bones[..],
        .weights = weights[..],
    };

    gltf::write_skinned_glb("test/out_oriented.glb", mesh)!!;
    defer (void)file::delete("test/out_oriented.glb");

    GltfStream stream = gltf::open("test/out_oriented.glb")!!;
    defer stream.close();
    stream.load_all_buffers()!!;

    Skin skin = stream.gltf.skins[0];
    assert(skin.joints.len() == 3);

    // Compose the chain by hand. World, not local: a child's rotation is stored
    // relative to its parent's, so reading a local one back would only prove
    // the writer agrees with itself.
    Matrix4f[3] world;
    world[0] = stream.gltf.nodes[skin.joints[0]].local_matrix();
    world[1] = world[0].mul(stream.gltf.nodes[skin.joints[1]].local_matrix());
    world[2] = world[1].mul(stream.gltf.nodes[skin.joints[2]].local_matrix());

    Vec3[3] axis = { { 0, 1, 0 }, { 1, 0, 0 }, { 0, 0, 1 } };
    Vec3[3] origin = { { 0, 0, 0 }, { 0, 2, 0 }, { 3, 2, 0 } };

    for (usz i = 0; i < 3; i++) {
        // A bone runs along its node's -Z; column 2 of a column-major matrix is
        // where local +Z ended up, so the bone is its negation.
        assert(near(-world[i].m[8], axis[i].x), "joint %d bone axis x", i);
        assert(near(-world[i].m[9], axis[i].y), "joint %d bone axis y", i);
        assert(near(-world[i].m[10], axis[i].z), "joint %d bone axis z", i);

        assert(near(world[i].m[12], origin[i].x), "joint %d position x", i);
        assert(near(world[i].m[13], origin[i].y), "joint %d position y", i);
        assert(near(world[i].m[14], origin[i].z), "joint %d position z", i);
    }

    // And the bind pose still cancels: world(joint) * inverseBind == identity,
    // which is what keeps the mesh undeformed until something is actually posed.
    Accessor bind = stream.gltf.accessors[skin.inverseBindAccessor];
    assert(bind.count == 3);

    for (usz i = 0; i < 3; i++) {
        Matrix4f inverse = stream.@cast_buffer(bind, (sz)i, Matrix4f);
        Matrix4f product = world[i].mul(inverse);
        for (usz e = 0; e < 16; e++) {
            float want = (e % 5 == 0) ? 1.0f : 0.0f;
            assert(near(product.m[e], want), "joint %d bind pose element %d", i, e);
        }
    }
}

// The old behaviour has to stay reachable: a caller with nothing but joint
// positions leaves direction zero and gets unrotated nodes, which is honest —
// the file then says nothing about which way the bones face rather than
// claiming they all face +Y.
fn void test_skeleton_without_direction_is_unrotated() {
    Vec3[3] positions = { { -1, 0, 0 }, { 1, 0, 0 }, { 0, 2, 0 } };
    uint[3] indices = { 0, 1, 2 };
    Bone[2] bones = {
        { .name = "root", .parent = -1, .position = { 0, 0, 0 } },
        { .name = "tip",  .parent =  0, .position = { 0, 2, 0 } },
    };
    float[6] weights = { 1, 0,  1, 0,  0, 1 };

    SkinnedMesh mesh = {
        .name = "Plain",
        .positions = positions[..],
        .indices = indices[..],
        .bones = bones[..],
        .weights = weights[..],
    };

    gltf::write_skinned_glb("test/out_plain.glb", mesh)!!;
    defer (void)file::delete("test/out_plain.glb");

    GltfStream stream = gltf::open("test/out_plain.glb")!!;
    defer stream.close();
    stream.load_all_buffers()!!;

    Skin skin = stream.gltf.skins[0];
    foreach (joint : skin.joints) {
        Quaternionf rotation = stream.gltf.nodes[joint].rotation;
        assert(near(rotation.v[0], 0.0) && near(rotation.v[1], 0.0)
            && near(rotation.v[2], 0.0) && near(rotation.v[3], 1.0),
            "an undirected bone should leave its node unrotated");
    }

    // Parent-relative translation, exactly as before.
    assert(near(stream.gltf.nodes[skin.joints[1]].translation.y, 2.0));
}

// --- Animation ---

fn void test_write_animation() {
    // A two-joint chain: the root turns, the child slides and pulses.
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint root = builder.add_node("root");
    uint child = builder.add_node("child", translation: { 0, 1, 0 });
    builder.add_child(root, child);
    builder.add_root(root);

    float[3] times = { 0.5, 1.5, 2.0 };
    Quaternionf[3] turns = { { 0, 0, 0, 1 }, { 0, 0.7071, 0, 0.7071 }, { 0, 0, 0, 1 } };
    Vec3[3] slides = { { 0, 1, 0 }, { 0, 2, 0 }, { 0, 1, 0 } };
    Vec3[3] pulses = { { 1, 1, 1 }, { 2, 2, 2 }, { 1, 1, 1 } };

    uint input = builder.add_times(times[..]);
    uint clip = builder.add_animation("Wave");
    builder.add_channel(clip, builder.add_sampler(clip, input, builder.add_rotations(turns[..])), root, ROTATION);
    builder.add_channel(clip, builder.add_sampler(clip, input, builder.add_vectors(slides[..])), child, TRANSLATION);
    builder.add_channel(clip, builder.add_sampler(clip, input, builder.add_vectors(pulses[..]), STEP), child, SCALE);

    builder.save_glb("test/out_animation.glb")!!;
    defer (void)file::delete("test/out_animation.glb");

    GltfStream stream = gltf::open("test/out_animation.glb")!!;
    defer stream.close();
    stream.load_all_buffers()!!;

    assert(stream.gltf.animations.len() == 1);
    Animation clip_back = stream.gltf.animations[0];
    assert(clip_back.name == "Wave");
    assert(clip_back.samplers.len() == 3);
    assert(clip_back.channels.len() == 3);

    // The duration the parser reports is read off the input accessor's bounds,
    // so a sampler input written without min/max reads back as 0..0 and every
    // clip in the file claims to be instantaneous.
    assert(near(clip_back.min_time, 0.5) && near(clip_back.max_time, 2.0));

    assert(clip_back.channels[0].target.node == root);
    assert(clip_back.channels[0].target.path == AnimationProperty.ROTATION);
    assert(clip_back.channels[1].target.node == child);
    assert(clip_back.channels[1].target.path == AnimationProperty.TRANSLATION);
    assert(clip_back.channels[2].target.path == AnimationProperty.SCALE);

    // LINEAR is the glTF default and is left out; STEP has to be written. Both
    // spellings are checked here because the omission and the parser's default
    // have to agree or every clip silently changes shape.
    assert(clip_back.samplers[0].interpolation == Interpolation.LINEAR);
    assert(clip_back.samplers[2].interpolation == Interpolation.STEP);

    // One run of key times shared by all three curves, which is the whole point
    // of samplers being separate from channels.
    assert(clip_back.samplers[0].input == clip_back.samplers[1].input);
    assert(clip_back.samplers[1].input == clip_back.samplers[2].input);

    Accessor rotations = stream.gltf.accessors[clip_back.samplers[0].output];
    assert(rotations.count == 3 && rotations.type == AccessorType.VEC4);
    for (uint i = 0; i < 3; i++) {
        Vec4 read = stream.@cast_buffer(rotations, i, Vec4);
        assert(near(read.x, turns[i].v[0]) && near(read.y, turns[i].v[1])
            && near(read.z, turns[i].v[2]) && near(read.w, turns[i].v[3]));
    }

    Accessor translations = stream.gltf.accessors[clip_back.samplers[1].output];
    assert(translations.count == 3 && translations.type == AccessorType.VEC3);
    for (uint i = 0; i < 3; i++) {
        Vec3 read = stream.@cast_buffer(translations, i, Vec3);
        assert(near(read.y, slides[i].y));
    }
}

fn void test_animation_views_have_no_target() {
    // glTF reserves bufferView.target for vertex and index data; a view without
    // one is how a reader is told it holds animation or skin data instead.
    // Nothing here is vertex data, so nothing may carry a target.
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint node = builder.add_node("joint");
    builder.add_root(node);

    float[2] times = { 0, 1 };
    Quaternionf[2] turns = { { 0, 0, 0, 1 }, { 0, 0, 0, 1 } };
    Vec3[2] slides = { { 0, 0, 0 }, { 0, 1, 0 } };

    uint input = builder.add_times(times[..]);
    uint clip = builder.add_animation("Move");
    builder.add_channel(clip, builder.add_sampler(clip, input, builder.add_rotations(turns[..])), node, ROTATION);
    builder.add_channel(clip, builder.add_sampler(clip, input, builder.add_vectors(slides[..])), node, TRANSLATION);

    DString json = builder.to_json(mem);
    defer json.free();

    // Checked in the text: Targets has no "absent" value, so a parsed
    // BufferView cannot tell the two apart and only the JSON can answer.
    //
    // Matched with the value attached, because a channel's target is also
    // spelled "target" and is an object — the two bufferView targets are 34962
    // and 34963, so a digit is enough to tell them apart.
    assert(!json.str_view().contains(`"target":3`),
        "animation sampler data must not tag its bufferView with a target");
}

// --- Extras ---

fn void test_write_extras() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    builder.add_root(builder.add_node("root"));
    builder.set_extra("plan", "biped");
    builder.set_extra("tags", "biped, humanoid");
    builder.set_extra("version", "1");

    // Last write wins, so metadata can be assembled in pieces.
    builder.set_extra("plan", "quadruped");

    // A value typed by a human, not an exporter: it has to survive as itself
    // rather than ending the JSON string early.
    builder.set_extra("name", `The "Big" Pack`);

    // Checked in the text rather than through the parser: a JSON object with
    // the same key twice collapses on the way back in, so a builder that
    // appended instead of replacing reads back correctly here while writing a
    // file whose first "plan" some other parser takes instead.
    DString json = builder.to_json(mem);
    defer json.free();
    assert(count_of(json.str_view(), `"plan":`) == 1, "a replaced key must be written once");

    builder.save_glb("test/out_extras.glb")!!;
    defer (void)file::delete("test/out_extras.glb");

    GltfStream stream = gltf::open("test/out_extras.glb")!!;
    defer stream.close();

    assert(stream.gltf.extras.len() == 4, "one entry per key, not per set_extra call");
    assert(stream.gltf.extras["plan"]!! == "quadruped");
    assert(stream.gltf.extras["tags"]!! == "biped, humanoid");
    assert(stream.gltf.extras["version"]!! == "1");
    assert(stream.gltf.extras["name"]!! == `The "Big" Pack`);
}

fn void test_no_extras_writes_no_object() {
    // A document that says nothing about itself must not carry an empty extras
    // object: read_pack-style callers treat its presence as a claim.
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();

    assert(!json.str_view().contains(`"extras"`));
}

// --- Physics ---

fn void test_write_physics() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    // Two shapes, so the index a collider names has to be the right one rather
    // than the only one.
    uint sphere = builder.add_shape({ .type = SPHERE, .radius = 0.4 });
    uint capsule = builder.add_shape({
        .type = CAPSULE,
        .height = 1.2,
        .radius_bottom = 0.25,
        .radius_top = 0.3,
    });

    // AVERAGE is the zero value of PhysicsCombine and the parser's default is
    // MULTIPLY, so a material that does not write its combine rules out loud
    // reads back as a different material.
    uint material = builder.add_physics_material({
        .static_friction = 0.6,
        .dynamic_friction = 0.4,
        .restitution = 0.2,
        .friction_combine = AVERAGE,
        .restitution_combine = MINIMUM,
    });

    CollisionFilter filter;
    filter.systems.init(mem);
    filter.colliding_with.init(mem);
    filter.not_colliding.init(mem);
    defer filter.free();
    filter.systems.push("limbs");
    filter.colliding_with.push("ground");
    filter.colliding_with.push("props");
    filter.not_colliding.push("limbs");
    uint filter_index = builder.add_collision_filter(filter);

    PhysicsJoint settings;
    settings.angular_limits.init(mem);
    settings.linear_limits.init(mem);
    settings.drives.init(mem);
    defer settings.free();
    settings.angular_limits.push({ .axes = { 0, 1, 1 }, .min = -0.4, .max = 0.4 });
    uint joint_settings = builder.add_physics_joint_settings(settings);

    uint pelvis = builder.add_node("pelvis");
    uint thigh = builder.add_node("thigh", translation: { 0, -0.5, 0 });
    uint sensor = builder.add_node("sensor", translation: { 0, -1.2, 0 });
    builder.add_child(pelvis, thigh);
    builder.add_child(pelvis, sensor);
    builder.add_root(pelvis);

    builder.add_motion(pelvis, {
        .mass = 12.5,
        .gravity_factor = 0.8,
        .linear_dampening = 0.05,
        .angular_dampening = 0.1,
        .mass_center = { 0, 0.1, 0 },
        .inertia_diagonal = { 0.3, 0.2, 0.3 },
        .inertia_orientation = { 0, 0, 0, 1 },
        .angular_velocity = { 1, 0, 0 },
    });

    builder.add_collider(thigh, {
        .shape = (int)capsule,
        .node = -1,
        .material = (int)material,
        .collision_filter = (int)filter_index,
        .mesh = -1,
        .base_node = -1,
    });

    // The same object under a different key: a trigger reports overlaps rather
    // than resisting them, and the parser tells the two apart by the key alone.
    builder.add_collider(sensor, {
        .shape = (int)sphere,
        .node = -1,
        .material = -1,
        .collision_filter = -1,
        .mesh = -1,
        .base_node = -1,
        .is_trigger = true,
    });

    builder.add_node_joint(thigh, pelvis, joint_settings, enable_collision: true);

	// Collision-only hull geometry can live as a mesh resource without a scene
	// node. This is the compact spelling an articulated rig uses for one hull per
	// bone: the mesh bytes exist, while nothing visual is added to the scene.
	Vec3[4] hull_points = {
		{ 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 },
	};
	uint[12] hull_indices = { 0, 2, 1, 0, 1, 3, 0, 3, 2, 1, 2, 3 };
	WriteAttribute[1] hull_attributes = {
		{ .name = "POSITION", .accessor = builder.add_positions(hull_points[..]) },
	};
	uint hull_mesh = builder.add_mesh("pelvis.collider");
	builder.add_primitive(hull_mesh, hull_attributes[..],
		indices: (int)builder.add_indices(hull_indices[..]));
	uint hull_body = builder.add_node("hull-body");
	builder.add_root(hull_body);
	builder.add_collider(hull_body, {
		.convex_hull = true,
		.shape = -1,
		.node = -1,
		.mesh = (int)hull_mesh,
		.material = -1,
		.collision_filter = -1,
		.base_node = -1,
	});

    // Named once each, however many objects use them.
    DString json = builder.to_json(mem);
    defer json.free();
    assert(count_of(json.str_view(), `"extensionsUsed"`) == 1);
    assert(json.str_view().contains(`"extensionsUsed":["KHR_implicit_shapes","KHR_physics_rigid_bodies"]`),
        "both extensions have to be declared, and each only once");

    builder.save_glb("test/out_physics.glb")!!;
    defer (void)file::delete("test/out_physics.glb");

    GltfStream stream = gltf::open("test/out_physics.glb")!!;
    defer stream.close();

    assert(stream.gltf.shapes.len() == 2);
    Shape capsule_back = stream.gltf.shapes[capsule];
    assert(capsule_back.type == ShapeType.CAPSULE);
    assert(near(capsule_back.height, 1.2));
    assert(near(capsule_back.radius_bottom, 0.25));
    assert(near(capsule_back.radius_top, 0.3));
    assert(stream.gltf.shapes[sphere].type == ShapeType.SPHERE);
    assert(near(stream.gltf.shapes[sphere].radius, 0.4));

    assert(stream.gltf.physics_materials.len() == 1);
    PhysicsMaterial material_back = stream.gltf.physics_materials[material];
    assert(near(material_back.static_friction, 0.6));
    assert(near(material_back.dynamic_friction, 0.4));
    assert(near(material_back.restitution, 0.2));
    assert(material_back.friction_combine == PhysicsCombine.AVERAGE);
    assert(material_back.restitution_combine == PhysicsCombine.MINIMUM);

    assert(stream.gltf.collision_filters.len() == 1);
    CollisionFilter filter_back = stream.gltf.collision_filters[filter_index];
    assert(filter_back.systems.len() == 1 && filter_back.systems[0] == "limbs");
    assert(filter_back.colliding_with.len() == 2);
    assert(filter_back.colliding_with[0] == "ground" && filter_back.colliding_with[1] == "props");
    assert(filter_back.not_colliding.len() == 1 && filter_back.not_colliding[0] == "limbs");

    Node pelvis_back = stream.gltf.nodes[pelvis];
    assert(pelvis_back.has_motion());
    Motion motion_back = stream.gltf.motions[(uint)pelvis_back.motion];
    assert(near(motion_back.mass, 12.5));
    assert(near(motion_back.gravity_factor, 0.8));
    assert(near(motion_back.linear_dampening, 0.05));
    assert(near(motion_back.angular_dampening, 0.1));
    assert(!motion_back.is_kinematic);
    assert(near(motion_back.mass_center.y, 0.1));
    assert(near(motion_back.inertia_diagonal.x, 0.3) && near(motion_back.inertia_diagonal.y, 0.2));
    assert(near(motion_back.inertia_orientation.v[3], 1.0));
    assert(near(motion_back.angular_velocity.x, 1.0));
    assert(!is_set(motion_back.linear_velocity), "a velocity nobody set must not arrive as one");

    Node thigh_back = stream.gltf.nodes[thigh];
    assert(thigh_back.has_collider());
    Collider collider_back = stream.gltf.colliders[(uint)thigh_back.collider];
    assert(collider_back.shape == (int)capsule);
    assert(collider_back.material == (int)material);
    assert(collider_back.collision_filter == (int)filter_index);
    assert(!collider_back.is_trigger);
    assert(!collider_back.convex_hull);
    assert(collider_back.base_node == (int)thigh);

    Node sensor_back = stream.gltf.nodes[sensor];
    assert(sensor_back.has_collider());
    Collider trigger_back = stream.gltf.colliders[(uint)sensor_back.collider];
    assert(trigger_back.is_trigger, "a trigger written under 'collider' would resist instead of report");
    assert(trigger_back.shape == (int)sphere);
    assert(!trigger_back.has_material() && !trigger_back.has_filter());

	Node hull_body_back = stream.gltf.nodes[hull_body];
	assert(hull_body_back.has_collider());
	Collider hull_back = stream.gltf.colliders[(uint)hull_body_back.collider];
	assert(hull_back.convex_hull);
	assert(hull_back.mesh == (int)hull_mesh);
	assert(!hull_back.has_shape() && !hull_back.has_node());

    // The joint hangs on one of the two bodies and names the other.
    assert(thigh_back.has_joint());
    assert(thigh_back.joint == (int)joint_settings);
    assert(thigh_back.connected_node == (int)pelvis);
    assert(thigh_back.enable_collision);
    assert(!pelvis_back.has_joint(), "the joint is written once, not from both ends");
}

// A limit over two axes is a cone, and the two things that could quietly turn
// it into a pair of hinges are the writer splitting the mask and the parser
// splitting the array.
fn void test_joint_limits_and_drives() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    PhysicsJoint settings;
    settings.angular_limits.init(mem);
    settings.linear_limits.init(mem);
    settings.drives.init(mem);
    defer settings.free();

    // Locked: the bodies stay coincident. Both bounds are zero, which is the
    // case an "omit what is zero" writer loses — an absent bound reads as free.
    settings.linear_limits.push({ .axes = { 1, 1, 1 }, .min = 0, .max = 0 });
    settings.angular_limits.push({ .axes = { 0, 1, 1 }, .min = -0.4, .max = 0.4, .stiffness = 90, .damping = 4 });
    settings.drives.push({
        .type = ANGULAR,
        .drive = FORCE,
        .axis = 1,
        .position_target = 0.35,
        .velocity_target = 0.1,
        .max_force = 25,
        .stiffness = 120,
        .damping = 8,
    });

    uint joint_settings = builder.add_physics_joint_settings(settings);
    uint anchor = builder.add_node("anchor");
    uint swing = builder.add_node("swing");
    builder.add_child(anchor, swing);
    builder.add_root(anchor);
    builder.add_node_joint(swing, anchor, joint_settings);

    // Checked in the text as well: one array holding both axes is what makes it
    // a cone, and a parser that merges two entries back into one mask would
    // hide a writer that split them.
    DString json = builder.to_json(mem);
    defer json.free();
    assert(json.str_view().contains(`"angularAxes":[1,2]`), "the cone's axes belong to one limit");
    assert(count_of(json.str_view(), `"angularAxes"`) == 1);
    assert(json.str_view().contains(`"linearAxes":[0,1,2],"min":0,"max":0`), "a locked axis has to say so");

    builder.save_glb("test/out_joint.glb")!!;
    defer (void)file::delete("test/out_joint.glb");

    GltfStream stream = gltf::open("test/out_joint.glb")!!;
    defer stream.close();

    assert(stream.gltf.physics_joints.len() == 1);
    PhysicsJoint back = stream.gltf.physics_joints[joint_settings];

    assert(back.angular_limits.len() == 1, "two angular axes are one cone, not two hinges");
    Limit cone = back.angular_limits[0];
    assert(cone.axes.x == 0 && cone.axes.y == 1 && cone.axes.z == 1);
    assert(near(cone.min, -0.4) && near(cone.max, 0.4));
    assert(near(cone.stiffness, 90) && near(cone.damping, 4));

    assert(back.linear_limits.len() == 1);
    Limit locked = back.linear_limits[0];
    assert(locked.axes.x == 1 && locked.axes.y == 1 && locked.axes.z == 1);
    assert(locked.min == 0 && locked.max == 0);
    assert(locked.stiffness == 0 && locked.damping == 0);

    assert(back.drives.len() == 1);
    Drive drive = back.drives[0];
    assert(drive.type == DriveType.ANGULAR);
    assert(drive.drive == DriveMode.FORCE);
    assert(drive.axis == 1);
    assert(near(drive.position_target, 0.35));
    assert(near(drive.velocity_target, 0.1));
    assert(near(drive.max_force, 25));
    assert(near(drive.stiffness, 120));
    assert(near(drive.damping, 8));
}

// The parser fills an absent mass with 1 and absent damping with 0.9, so a body
// that really is massless and undamped only survives if those are written.
fn void test_motion_zero_survives_parser_defaults() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint node = builder.add_node("ghost");
    builder.add_root(node);

    Motion still;
    still.is_kinematic = true;
    builder.add_motion(node, still);

    builder.save_glb("test/out_motion.glb")!!;
    defer (void)file::delete("test/out_motion.glb");

    GltfStream stream = gltf::open("test/out_motion.glb")!!;
    defer stream.close();

    Motion back = stream.gltf.motions[(uint)stream.gltf.nodes[node].motion];
    assert(back.is_kinematic);
    assert(back.mass == 0);
    assert(back.gravity_factor == 0);
    assert(back.linear_dampening == 0);
    assert(back.angular_dampening == 0);
    assert(!is_set(back.mass_center) && !is_set(back.inertia_diagonal));
    assert(!is_set(back.linear_velocity) && !is_set(back.angular_velocity));
}

// CUSTOM_materials_layers, out and back in again.
//
// Three layers that differ in every field the parser has a branch for — the two
// mask sources, a non-default channel, an inverted mask, a blend mode, an alpha
// riding in baseColorFactor, a separate opacity beside it, and a layer switched
// off — plus the base material's height data, which is the half of the
// extension core glTF has no slot for.
//
// The texture assertions are the ones worth reading twice: `layer_texture`
// resolves a textureInfo's index through the textures array to the image it
// names, so what comes back out of a slot that was written as a *texture* index
// is an *image* index. That asymmetry is why the writer has structs of its own,
// and this is what holds it to being the only difference between them.
fn void test_write_material_layers() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    // The parser never decodes an image, so three bytes are as good as a PNG
    // and keep the fixture readable.
    char[3] bytes = { 1, 2, 3 };
    uint splat_image = builder.add_image("splat", bytes[..], ImageType.IMAGE_PNG);
    uint height_image = builder.add_image("height", bytes[..], ImageType.IMAGE_PNG);
    uint splat = builder.add_texture(splat_image);
    uint height = builder.add_texture(height_image);

    uint material = builder.add_material("terrain");
    uint stack = builder.add_material_layers(
        material, gltf::texture_ref((int)height), { .strength = 0.4, .distance = 2.0 }
    );

    WriteMaterialLayer rock = gltf::material_layer("rock");
    rock.blend_mode = MULTIPLY;
    rock.baseColorFactor = { 0.2, 0.4, 0.6, 0.5 };
    rock.opacity = 0.75;
    rock.metallicFactor = 0.25;
    rock.baseColorTexture = gltf::texture_ref((int)splat);
    rock.mask.source = TEXTURE;
    rock.mask.channel = G;
    rock.mask.texture = gltf::texture_ref((int)splat);
    rock.mask.invert = true;
    builder.add_layer(stack, rock);

    WriteMaterialLayer moss = gltf::material_layer("moss");
    moss.blend_mode = SCREEN;
    moss.emissiveFactor = { 0.1, 0.2, 0.3 };
    moss.subsurface = { .weight = 0.5, .radius = { 0.4, 0.5, 0.6 } };
    moss.mask.source = VERTEX_COLOR;
    moss.mask.channel = B;
    moss.mask.attribute = "COLOR_1";
    moss.enabled = false;
    builder.add_layer(stack, moss);

    // A layer that states nothing, to hold the defaults to being a round trip
    // rather than a set of numbers that happen to agree.
    builder.add_layer(stack, gltf::material_layer());

    Vec3[3] triangle = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };
    uint[3] indices = { 0, 1, 2 };
    uint positions = builder.add_positions(triangle[..]);
    uint mesh = builder.add_mesh("terrain");
    builder.add_primitive(
        mesh, {{ "POSITION", positions }}, indices: (int)builder.add_indices(indices[..]),
        material: (int)material
    );
    builder.add_root(builder.add_node("terrain", mesh: (int)mesh));

    // Named once in extensionsUsed and once on the material, and nowhere else.
    DString json = builder.to_json(mem);
    defer json.free();
    assert(count_of(json.str_view(), `"CUSTOM_materials_layers"`) == 2,
        "declared once and used once");
    assert(json.str_view().contains(`,{}]`), "a layer that states nothing writes nothing");

    builder.save_glb("test/out_layers.glb")!!;
    defer (void)file::delete("test/out_layers.glb");

    GltfStream stream = gltf::open("test/out_layers.glb")!!;
    defer stream.close();

    Material* back = stream.gltf.materials.get_ref(material);
    assert(back.has_layers());
    assert(back.layers_ext.layers.len() == 3);
    assert(back.layers_ext.heightTexture.source == (int)height_image, "the base height map is an image index");
    assert(near(back.layers_ext.bump.strength, 0.4));
    assert(near(back.layers_ext.bump.distance, 2.0));

    MaterialLayer first = back.layers_ext.layers[0];
    assert(first.name == "rock");
    assert(first.blend_mode == LayerBlendMode.MULTIPLY);
    assert(near(first.baseColorFactor.x, 0.2) && near(first.baseColorFactor.w, 0.5));
    assert(near(first.metallicFactor, 0.25));
    assert(near(first.opacity, 0.75), "the opacity beside the alpha, not folded into it");
    assert(first.baseColorTexture.source == (int)splat_image);
    assert(first.mask.source == LayerMaskSource.TEXTURE);
    assert(first.mask.channel == LayerMaskChannel.G);
    assert(first.mask.texture.source == (int)splat_image);
    assert(first.mask.invert);

    MaterialLayer second = back.layers_ext.layers[1];
    assert(second.name == "moss");
    assert(second.blend_mode == LayerBlendMode.SCREEN);
    assert(second.mask.source == LayerMaskSource.VERTEX_COLOR);
    assert(second.mask.channel == LayerMaskChannel.B);
    assert(second.mask.attribute == "COLOR_1");
    assert(!second.mask.invert);
    assert(near(second.emissiveFactor.z, 0.3));
    assert(near(second.subsurface.weight, 0.5) && near(second.subsurface.radius.y, 0.5));
    assert(!second.enabled, "a disabled layer stays disabled");

    MaterialLayer third = back.layers_ext.layers[2];
    assert(third.name.len == 0);
    assert(third.enabled && near(third.opacity, 1.0));
    assert(third.blend_mode == LayerBlendMode.MIX);
    assert(third.mask.source == LayerMaskSource.NONE);
    assert(third.mask.channel == LayerMaskChannel.R);
    assert(near(third.baseColorFactor.x, 1.0) && near(third.baseColorFactor.w, 1.0));
    assert(near(third.metallicFactor, 1.0) && near(third.roughnessFactor, 1.0));
    assert(third.baseColorTexture.source == -1 && third.normalTexture.source == -1);
    assert(near(third.bump.strength, 1.0) && near(third.bump.distance, 1.0));
}

// KHR_texture_transform on a layer's own maps, out and back in again.
//
// The core material's transform has a test of its own above. This is the half
// that had none, and it is the half a terrain is made of: the exporter writes
// one Mapping node per layer, so a ground tiling three times with a gravel layer
// tiling seven is two transforms in one material and a reader that parses only
// the first draws the gravel at the ground's density.
//
// Every slot a layer has carries one here — albedo, normal and the mask — because
// they go out through one emitter and come back through one parser, and a check
// on the albedo alone would pass on a parser that read `pbrMetallicRoughness` and
// stopped.
fn void test_layer_texture_transforms_round_trip() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] bytes = { 1, 2, 3 };
    uint ground_image = builder.add_image("ground", bytes[..], ImageType.IMAGE_PNG);
    uint gravel_image = builder.add_image("gravel", bytes[..], ImageType.IMAGE_PNG);
    uint ground = builder.add_texture(ground_image);
    uint gravel = builder.add_texture(gravel_image);

    WriteTextureRef base = gltf::texture_ref((int)ground);
    base.scale = { 3, 3 };
    base.offset = { 0.25, 0.5 };
    uint material = builder.add_material("terrain", base_color_texture: base);

    uint stack = builder.add_material_layers(material, gltf::texture_ref(-1));

    WriteTextureRef detail = gltf::texture_ref((int)gravel);
    detail.scale = { 7, 7 };
    detail.offset = { 0, -6 };

    WriteMaterialLayer grit = gltf::material_layer("grit");
    grit.baseColorTexture = detail;
    grit.normalTexture = detail;
    grit.mask.source = TEXTURE;
    grit.mask.channel = G;
    grit.mask.texture = detail;
    builder.add_layer(stack, grit);

    assert(builder.any_layer_texture_transform(), "a layer's transform is one the document declares");

    builder.add_root(builder.add_node("terrain"));

    DString json = builder.to_json(mem);
    defer json.free();
    assert(json.str_view().contains(`"scale":[7,7]`), "the layer's own scale is written");

    builder.save_glb("test/out_layer_transform.glb")!!;
    defer (void)file::delete("test/out_layer_transform.glb");

    GltfStream stream = gltf::open("test/out_layer_transform.glb")!!;
    defer stream.close();

    Material* back = stream.gltf.materials.get_ref(material);
    // The core material's, which is what a base surface tiles at.
    assert(near(back.baseColorTexture.scale.x, 3) && near(back.baseColorTexture.scale.y, 3));
    assert(near(back.baseColorTexture.offset.y, 0.5));

    // And the layer's, on all three of its slots.
    MaterialLayer layer = back.layers_ext.layers[0];
    assert(near(layer.baseColorTexture.scale.x, 7) && near(layer.baseColorTexture.offset.y, -6));
    assert(near(layer.normalTexture.scale.y, 7) && near(layer.normalTexture.offset.y, -6));
    assert(near(layer.mask.texture.scale.x, 7) && near(layer.mask.texture.offset.y, -6));
    // A rotation nobody wrote comes back as none rather than as noise.
    assert(layer.baseColorTexture.rotation == 0 && back.baseColorTexture.rotation == 0);
}

// A material carrying no layers writes no extensions object, and a document
// with no layered material anywhere does not declare the extension. The absent
// case is the one every material in every other test takes, so it is worth one
// check of its own rather than being assumed by all of them.
fn void test_a_material_without_layers_declares_nothing() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    builder.add_material("plain");
    builder.add_root(builder.add_node("plain"));

    DString json = builder.to_json(mem);
    defer json.free();
    assert(!json.str_view().contains("CUSTOM_materials_layers"));
    assert(!json.str_view().contains(`"extensions"`));
}

// The maps beyond the base colour, and a transform on one of them.
//
// All four textureInfos go through one emitter, so the transform is checked on
// the base colour and the scalars on the two that carry one — between them that
// covers every branch the emitter has.
fn void test_write_material_maps() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] bytes = { 1, 2, 3 };
    uint albedo = builder.add_texture(builder.add_image("albedo", bytes[..], ImageType.IMAGE_PNG));
    uint normal = builder.add_texture(builder.add_image("normal", bytes[..], ImageType.IMAGE_PNG));
    uint ao = builder.add_texture(builder.add_image("ao", bytes[..], ImageType.IMAGE_PNG));
    uint glow = builder.add_texture(builder.add_image("glow", bytes[..], ImageType.IMAGE_PNG));
    uint surface = builder.add_texture(builder.add_image("surface", bytes[..], ImageType.IMAGE_PNG));

    // A tiling floor: one image repeated four times across the surface.
    WriteTextureRef tiled = gltf::texture_ref((int)albedo);
    tiled.scale = { 4, 4 };
    tiled.offset = { 0.25, 0.5 };

    // The surface map tiles with the albedo, as one material's maps do.
    WriteTextureRef surfaced = tiled;
    surfaced.texture = (int)surface;

    uint material = builder.add_material("floor", base_color_texture: tiled, double_sided: true);
    builder.set_material_maps(
        material,
        normal: gltf::texture_ref((int)normal), normal_scale: 0.5,
        occlusion: gltf::texture_ref((int)ao), occlusion_strength: 0.75,
        emissive: gltf::texture_ref((int)glow), emissive_factor: { 0.1, 0.2, 0.3 },
        metallic_roughness: surfaced
    );

    builder.add_root(builder.add_node("floor"));

    DString json = builder.to_json(mem);
    defer json.free();
    assert(json.str_view().contains(`"KHR_texture_transform"`), "a transform declares the extension");
    assert(json.str_view().contains(`"scale":0.5`), "the normal scale is written when it is not 1");
    assert(json.str_view().contains(`"strength":0.75`), "and so is the occlusion strength");
    assert(json.str_view().contains(`"doubleSided":true`));

    builder.save_glb("test/out_maps.glb")!!;
    defer (void)file::delete("test/out_maps.glb");

    GltfStream stream = gltf::open("test/out_maps.glb")!!;
    defer stream.close();

    Material back = stream.gltf.materials[material];
    assert(back.doubleSided);
    assert(back.name == "floor", "the material keeps its name");
    assert(stream.gltf.images[4].name == "surface", "and an image its own");
    // Every source comes back as an *image* index, the parser having resolved it
    // through the textures array — the asymmetry WriteTextureRef exists for.
    assert(back.normalTexture.source == 1);
    assert(back.occlusionTexture.source == 2);
    assert(back.emissiveTexture.source == 3);
    assert(back.metallicRoughnessTexture.source == 4);
    assert(near(back.emissiveFactor.x, 0.1) && near(back.emissiveFactor.z, 0.3));

    // The transform rode across on the two maps that carry it and nowhere else.
    assert(near(back.baseColorTexture.scale.x, 4) && near(back.baseColorTexture.scale.y, 4));
    assert(near(back.baseColorTexture.offset.x, 0.25) && near(back.baseColorTexture.offset.y, 0.5));
    assert(near(back.metallicRoughnessTexture.scale.x, 4) && near(back.metallicRoughnessTexture.offset.y, 0.5));
    assert(near(back.normalTexture.scale.x, 1) && near(back.normalTexture.scale.y, 1));
}

// An untransformed material declares no KHR_texture_transform. The extension is
// declared per document, so one identity transform written out of habit would
// make every file claim an extension it does not use.
fn void test_no_transform_declares_no_extension() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] bytes = { 1, 2, 3 };
    uint texture = builder.add_texture(builder.add_image("t", bytes[..], ImageType.IMAGE_PNG));
    builder.add_material("plain", base_color_texture: gltf::texture_ref((int)texture));
    builder.add_root(builder.add_node("plain"));

    DString json = builder.to_json(mem);
    defer json.free();
    assert(!json.str_view().contains("KHR_texture_transform"));
    assert(json.str_view().contains(`"baseColorTexture":{"index":0}`), "just the index");
}

// A camera and a directional light, which is what makes an exported scene open
// framed and lit rather than framed by whatever the viewer guessed.
fn void test_write_camera_and_light() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint camera = builder.add_camera("eye", 0.785398, 0.01, zfar: 500);
    uint light = builder.add_light("sun", LightType.DIRECTIONAL, { 1, 0.9, 0.8 }, intensity: 2.5);

    uint camera_node = builder.add_node("eye", translation: { 0, 2, 5 });
    builder.set_node_camera(camera_node, camera);
    builder.add_root(camera_node);

    uint light_node = builder.add_node("sun");
    builder.set_node_light(light_node, light);
    builder.add_root(light_node);

    DString json = builder.to_json(mem);
    defer json.free();
    // The lights live at the document level and a node names one by index; the
    // camera is core glTF and needs no extension at all.
    assert(count_of(json.str_view(), `"KHR_lights_punctual"`) == 3,
        "declared, the document array, and the node that names it");
    assert(!json.str_view().contains(`"aspectRatio"`), "unstated, so a viewer uses its own viewport");

    builder.save_glb("test/out_camera.glb")!!;
    defer (void)file::delete("test/out_camera.glb");

    GltfStream stream = gltf::open("test/out_camera.glb")!!;
    defer stream.close();

    assert(stream.gltf.cameras.len() == 1);
    Camera back = stream.gltf.cameras[0];
    assert(back.type == CameraType.PERSPECTIVE);
    assert(near(back.perspective.yfov, 0.785398));
    assert(near(back.perspective.znear, 0.01));
    assert(near(back.perspective.zfar, 500));
    assert(stream.gltf.nodes[camera_node].has_camera());

    assert(stream.gltf.lights.len() == 1);
    Light lit = stream.gltf.lights[0];
    assert(lit.type == LightType.DIRECTIONAL);
    assert(near(lit.intensity, 2.5), "an intensity of zero is a light that is off");
    assert(near(lit.color[1], 0.9));
    assert(stream.gltf.nodes[light_node].light == 0);
}

fn void test_area_light_round_trip() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint light = builder.add_area_light("canopy", AreaLightShape.DISK, 4.2, 4.2,
        color: { 0.8, 0.6, 0.4 }, power_watts: 1000, spread: (float)math::PI, range: 37);
    uint unlimited = builder.add_area_light("unlimited", AreaLightShape.SQUARE, 1, 1);
    uint node = builder.add_node("canopy", translation: { 1, 2, 3 });
    builder.set_node_area_light(node, light);
    builder.add_root(node);

    DString json = builder.to_json(mem);
    defer json.free();
    assert(count_of(json.str_view(), `"CUSTOM_lights_area"`) == 3,
        "declared, root array and node reference");
    assert(json.str_view().contains(`"powerWatts":1000`));
    assert(json.str_view().contains(`"range":37`));
    assert(count_of(json.str_view(), `"range"`) == 1, "an absent area range stays absent");

    builder.save_glb("test/out_area_light.glb")!!;
    defer (void)file::delete("test/out_area_light.glb");
    GltfStream stream = gltf::open("test/out_area_light.glb")!!;
    defer stream.close();

    assert(stream.gltf.area_lights.len() == 2);
    AreaLight back = stream.gltf.area_lights[0];
    assert(back.name == "canopy");
    assert(back.shape == AreaLightShape.DISK);
    assert(near(back.width, 4.2) && near(back.height, 4.2));
    assert(near(back.power_watts, 1000));
    assert(near(back.range, 37));
    assert(near(back.color[1], 0.6));
    assert(stream.gltf.area_lights[unlimited].range == 0, "a missing range keeps the reader fallback marker");
    assert(stream.gltf.nodes[node].area_light == 0);
}

// Morph targets: the displacements, the weights they start at and the names the
// tool on the other side of the file shows. Two targets on one primitive,
// because one would not prove the order survived, and the order is the only
// thing a weight has to address a target by.
fn void test_write_morph_targets() {
    Vec3[3] positions = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };
    Vec3[3] grow = { { 0, 0.5, 0 }, { 0, 0.5, 0 }, { 0, 2, 0 } };
    Vec3[3] bloom = { { 0.25, 0, 0 }, { -0.25, 0, 0 }, { 0, 0, 0.75 } };
    Vec3[3] bloom_normals = { { 0, 0, 1 }, { 0, 0, 1 }, { 0, 0, 1 } };
    uint[3] indices = { 0, 1, 2 };

    GltfBuilder builder = gltf::builder();
    defer builder.free();

    WriteAttribute[1] base = { { .name = "POSITION", .accessor = builder.add_positions(positions[..]) } };
    uint mesh = builder.add_mesh("Flower");
    uint primitive = builder.add_primitive(mesh, base[..], indices: (int)builder.add_indices(indices[..]));

    WriteAttribute[1] grow_delta = { { .name = "POSITION", .accessor = builder.add_positions(grow[..]) } };
    WriteAttribute[2] bloom_delta = {
        { .name = "POSITION", .accessor = builder.add_positions(bloom[..]) },
        { .name = "NORMAL", .accessor = builder.add_vec3(bloom_normals[..]) },
    };
    assert(builder.add_morph_target(mesh, primitive, grow_delta[..]) == 0);
    assert(builder.add_morph_target(mesh, primitive, bloom_delta[..]) == 1);

    float[2] weights = { 1, 0.25 };
    String[2] names = { "grow", "bloom" };
    builder.set_mesh_weights(mesh, weights[..]);
    builder.set_target_names(mesh, names[..]);

    uint node = builder.add_node("Flower", mesh: (int)mesh);
    builder.add_root(node);
    // The per-copy channel over the top of the mesh's defaults: this one node is
    // wearing something the shape does not default to.
    float[2] worn = { 0.75, 0.5 };
    builder.set_node_weights(node, worn[..]);

    DString json = builder.to_json(mem);
    defer json.free();
    assert(json.str_view().contains(`"weights":[0.75,0.5]`), "the node's own weights");
    // targetNames is an extras convention this library's own parser keeps no
    // room for, so the JSON is the only place it can be checked.
    assert(json.str_view().contains(`"extras":{"targetNames":["grow","bloom"]}`));

    builder.save_glb("test/out_morph.glb")!!;
    defer (void)file::delete("test/out_morph.glb");

    GltfStream stream = gltf::open("test/out_morph.glb")!!;
    defer stream.close();
    stream.load_all_buffers()!!;

    Mesh back = stream.gltf.meshes[0];
    assert(back.weights.len() == 2, "the defaults a reader shows before a clip plays");
    assert(near(back.weights[0], 1) && near(back.weights[1], 0.25));

    // And the node's override beside them, which is what a second copy of one
    // shape needs to wear a different expression.
    Node wearer = stream.gltf.nodes[0];
    assert(wearer.weights.len() == 2);
    assert(near(wearer.weights[0], 0.75) && near(wearer.weights[1], 0.5));

    Primitive shape = back.primitives[0];
    assert(shape.targets.len() == 2);
    // A target with no NORMAL leaves the base mesh's normals alone and one with
    // it moves them; the two have to stay told apart.
    assert(shape.targets[0].len() == 1, "grow moves positions only");
    assert(shape.targets[1].len() == 2, "bloom moves normals too");

    stream.@each_morph_position(shape, 0; Vec3 delta, sz i) {
        assert(delta.x == grow[i].x && delta.y == grow[i].y && delta.z == grow[i].z);
    }!!;
    stream.@each_morph_position(shape, 1; Vec3 delta, sz i) {
        assert(delta.x == bloom[i].x && delta.y == bloom[i].y && delta.z == bloom[i].z);
    }!!;

    // Bounds on a target's POSITION for the reason they are on the base mesh's:
    // the spec asks for them wherever the attribute is spelled POSITION, and a
    // displacement is still spelled POSITION.
    Accessor delta_bounds = stream.gltf.accessors[shape.targets[0].get("POSITION")!!];
    assert(near(delta_bounds.max[1], 2) && near(delta_bounds.min[0], 0));
}

// A clip driving the weights. AnimationProperty.WEIGHTS has been spelled since
// the parser was written and had nothing to point at — a mesh with no targets
// has no weights to move — so this is the first channel of its kind the library
// can write.
fn void test_write_morph_animation() {
    Vec3[3] positions = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };
    Vec3[3] open = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 1, 0 } };
    Vec3[3] lean = { { 0, 0, 0.5 }, { 0, 0, 0.5 }, { 0, 0, 0.5 } };

    GltfBuilder builder = gltf::builder();
    defer builder.free();

    WriteAttribute[1] base = { { .name = "POSITION", .accessor = builder.add_positions(positions[..]) } };
    uint mesh = builder.add_mesh("Sprout");
    uint primitive = builder.add_primitive(mesh, base[..]);

    WriteAttribute[1] open_delta = { { .name = "POSITION", .accessor = builder.add_positions(open[..]) } };
    WriteAttribute[1] lean_delta = { { .name = "POSITION", .accessor = builder.add_positions(lean[..]) } };
    builder.add_morph_target(mesh, primitive, open_delta[..]);
    builder.add_morph_target(mesh, primitive, lean_delta[..]);

    uint node = builder.add_node("Sprout", mesh: (int)mesh);
    builder.add_root(node);

    float[3] times = { 0, 0.5, 1 };
    // Two targets and three keys is six floats, not three: both weights at t=0,
    // then both at 0.5, then both at 1.
    float[6] keys = { 0, 0, 1, 0, 1, 1 };
    uint animation = builder.add_animation("bloom");
    uint sampler = builder.add_sampler(animation, builder.add_times(times[..]), builder.add_weight_keys(keys[..]));
    builder.add_channel(animation, sampler, node, AnimationProperty.WEIGHTS);

    builder.save_glb("test/out_morph_clip.glb")!!;
    defer (void)file::delete("test/out_morph_clip.glb");

    GltfStream stream = gltf::open("test/out_morph_clip.glb")!!;
    defer stream.close();
    stream.load_all_buffers()!!;

    Animation clip = stream.gltf.animations[0];
    assert(clip.name == "bloom");
    assert(near(clip.max_time, 1), "the duration, read off the sampler's input bounds");
    assert(clip.channels[0].target.path == AnimationProperty.WEIGHTS);
    assert(clip.channels[0].target.node == node);

    // The output is as long as keys times targets, and scalar. A reader that
    // sized it by the key count would run off the end of two thirds of it.
    Accessor output = stream.gltf.accessors[clip.samplers[0].output];
    assert(output.count == 6);
    assert(output.type == AccessorType.SCALAR);
    for (uint i = 0; i < 6; i++) {
        assert(near(stream.@cast_buffer(output, i, float), keys[i]));
    }
}

// A mesh with no targets writes none of the three keys. An empty "targets":[]
// is a mesh a validator rejects outright, and "weights":[] is a set of defaults
// for nothing.
fn void test_no_morph_targets_writes_no_keys() {
    Vec3[3] positions = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };

    GltfBuilder builder = gltf::builder();
    defer builder.free();

    WriteAttribute[1] base = { { .name = "POSITION", .accessor = builder.add_positions(positions[..]) } };
    uint mesh = builder.add_mesh("Plain");
    builder.add_primitive(mesh, base[..]);
    builder.add_root(builder.add_node("Plain", mesh: (int)mesh));

    DString json = builder.to_json(mem);
    defer json.free();
    assert(!json.str_view().contains(`"targets"`));
    assert(!json.str_view().contains(`"weights"`));
    assert(!json.str_view().contains(`"extras"`));
}

// A declared extension is used, a required one is used and required, and a
// document that declared none says nothing. Two of these cannot be inferred
// from anything the builder holds — an `image/ktx2` is CUSTOM_texture_ktx2 or
// KHR_texture_basisu depending on bytes the writer never reads — which is why
// the door exists at all. Both can be declared at once, and a name repeated is
// still one entry.
fn void test_declared_extensions() {
    Vec3[3] positions = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };

    GltfBuilder quiet = gltf::builder();
    defer quiet.free();
    WriteAttribute[1] base = { { .name = "POSITION", .accessor = quiet.add_positions(positions[..]) } };
    uint mesh = quiet.add_mesh("Plain");
    quiet.add_primitive(mesh, base[..]);
    quiet.add_root(quiet.add_node("Plain", mesh: (int)mesh));

    DString silent = quiet.to_json(mem);
    defer silent.free();
    assert(!silent.str_view().contains(`"extensionsUsed"`));
    assert(!silent.str_view().contains(`"extensionsRequired"`), "nothing asked, so nothing is demanded of a reader");

    GltfBuilder builder = gltf::builder();
    defer builder.free();
    WriteAttribute[1] attributes = { { .name = "POSITION", .accessor = builder.add_positions(positions[..]) } };
    uint shape = builder.add_mesh("Plain");
    builder.add_primitive(shape, attributes[..]);
    builder.add_root(builder.add_node("Plain", mesh: (int)shape));

    builder.require_extension(gltf::TEXTURE_KTX2_EXTENSION);
    builder.require_extension(gltf::TEXTURE_KTX2_EXTENSION);
    builder.require_extension(gltf::TEXTURE_BASISU_EXTENSION);
    builder.use_extension(gltf::NODE_VISIBILITY_EXTENSION);

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(count_of(text, `"CUSTOM_texture_ktx2"`) == 2, "used once and required once, however often it was declared");
    assert(count_of(text, `"KHR_texture_basisu"`) == 2, "a scene with one of each declares both");
    assert(count_of(text, `"KHR_node_visibility"`) == 1, "used but not required: a reader without it still gets the file");
    assert(text.contains(`"extensionsRequired":["CUSTOM_texture_ktx2","KHR_texture_basisu"]`));
}

fn void test_write_external_files_round_trip() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint f0 = builder.add_file("../packs/nature.glb#pine_a", "pine_a");
    uint f0_dup = builder.add_file("../packs/nature.glb#pine_a", "pine_a");
    uint f1 = builder.add_file("../buildings/house_stone.glb", "house_stone");
    assert(f0 == 0 && f0_dup == 0 && f1 == 1, "identical URIs deduplicate in files[]");

    uint n0 = builder.add_node("pine_01", translation: { 5, 0, 2 });
    builder.set_node_file(n0, f0);
    uint n1 = builder.add_node("house_01", translation: { 12, 0, 8 });
    builder.set_node_file(n1, f1);
    builder.add_root(n0);
    builder.add_root(n1);

    String path = "test/out_external_files.glb";
    builder.save_glb(path)!!;
    defer (void)file::delete(path);

    GltfStream stream = gltf::open(path)!!;
    defer stream.close();
    Gltf* parsed = &stream.gltf;

    assert(parsed.files.len() == 2);
    assert(parsed.files[0].uri == "../packs/nature.glb#pine_a");
    assert(parsed.files[0].name == "pine_a");
    assert(parsed.files[1].uri == "../buildings/house_stone.glb");
    assert(parsed.nodes.len() == 2);
    assert(parsed.nodes[0].has_file() && parsed.nodes[0].file == 0);
    assert(parsed.nodes[1].has_file() && parsed.nodes[1].file == 1);
}

// --- Khronos PBR material extensions (Phase 1) ---

fn void test_write_emissive_strength_round_trip() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint m_float = builder.add_material("glow_float");
    builder.set_material_maps(m_float, emissive_factor: { 1.0, 0.5, 0.25 });
    builder.set_material_emissive_strength(m_float, 4.5);

    uint m_int = builder.add_material("glow_int");
    builder.set_material_maps(m_int, emissive_factor: { 0.8, 0.8, 0.8 });
    builder.set_material_emissive_strength(m_int, 2.0);

    uint m_zero = builder.add_material("glow_zero");
    builder.set_material_emissive_strength(m_zero, 0.0);

    uint m_default = builder.add_material("glow_default");
    builder.set_material_emissive_strength(m_default, 1.0);

    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(text.contains(`"emissiveStrength":4.5`));
    assert(text.contains(`"emissiveStrength":2`), "integer float writes without decimal and must still parse via @num");
    assert(text.contains(`"emissiveStrength":0`));
    assert(count_of(text, `"KHR_materials_emissive_strength"`) == 4, "declared once + 3 non-default materials");
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    assert(near(stream.gltf.materials[m_float].emissiveStrength, 4.5));
    assert(near(stream.gltf.materials[m_int].emissiveStrength, 2.0));
    assert(near(stream.gltf.materials[m_zero].emissiveStrength, 0.0));
    assert(near(stream.gltf.materials[m_default].emissiveStrength, 1.0));
}

fn void test_write_ior_round_trip() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint m_water = builder.add_material("water");
    builder.set_material_ior(m_water, 1.333);

    uint m_int = builder.add_material("diamond_like");
    builder.set_material_ior(m_int, 2.0);

    uint m_default = builder.add_material("default_ior");
    builder.set_material_ior(m_default, 1.5);

    uint m_plain = builder.add_material("plain");
    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(text.contains(`"ior":1.33`));
    assert(text.contains(`"ior":2`));
    assert(!text.contains(`"ior":1.5`), "default IOR 1.5 must be omitted");
    assert(count_of(text, `"KHR_materials_ior"`) == 3, "declared once + 2 non-default materials");
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material water = stream.gltf.materials[m_water];
    assert(water.has_ior && near(water.ior, 1.333));

    Material int_mat = stream.gltf.materials[m_int];
    assert(int_mat.has_ior && near(int_mat.ior, 2.0));

    Material def_mat = stream.gltf.materials[m_default];
    assert(!def_mat.has_ior && near(def_mat.ior, 1.5));

    Material plain_mat = stream.gltf.materials[m_plain];
    assert(!plain_mat.has_ior && near(plain_mat.ior, 1.5));
}

fn void test_write_sheen_scalar_and_textured() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[4] sheen_bytes = { 10, 20, 30, 40 };
    uint sheen_img = builder.add_image("sheen_rgba", sheen_bytes[..], ImageType.IMAGE_PNG);
    uint sheen_samp = builder.add_texture_sampler(mag: NEAREST, wrap_s: CLAMP_TO_EDGE);
    uint sheen_tex = builder.add_texture(sheen_img, sampler: (int)sheen_samp);

    // Scalar-only sheen: roughness left at default 0.0 and omitted.
    uint m_scalar = builder.add_material("velvet");
    builder.set_material_sheen(m_scalar, color_factor: { 0.9, 0.4, 0.2 });

    // Roughness-only sheen (integer 1): color factor left at default {0,0,0} and omitted.
    uint m_rough = builder.add_material("matte_cloth");
    builder.set_material_sheen(m_rough, roughness_factor: 1.0);

    // Textured sheen sharing one RGBA texture with KHR_texture_transform.
    WriteTextureRef color_ref = gltf::texture_ref((int)sheen_tex);
    color_ref.offset = { 0.25, 0.5 };
    color_ref.scale = { 2, 3 };
    color_ref.rotation = 0.5;

    WriteTextureRef rough_ref = gltf::texture_ref((int)sheen_tex);
    rough_ref.offset = { 0.1, 0.2 };
    rough_ref.scale = { 4, 4 };

    uint m_tex = builder.add_material("satin");
    builder.set_material_sheen(
        m_tex,
        color_factor: { 1.0, 0.8, 0.6 },
        color_texture: color_ref,
        roughness_factor: 0.35,
        roughness_texture: rough_ref
    );

    assert(builder.any_texture_transform(), "transformed sheen texture must trigger KHR_texture_transform");
    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(text.contains(`"KHR_materials_sheen"`));
    assert(text.contains(`"KHR_texture_transform"`));
    assert(count_of(text, `"sheenColorFactor"`) == 2, "m_rough omits default {0,0,0} color factor");
    assert(count_of(text, `"sheenRoughnessFactor"`) == 2, "m_scalar omits default 0.0 roughness");
    assert(count_of(text, `"sheenColorTexture"`) == 1);
    assert(count_of(text, `"sheenRoughnessTexture"`) == 1);
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material scalar_back = stream.gltf.materials[m_scalar];
    assert(scalar_back.has_sheen());
    assert(near(scalar_back.sheen.color_factor.x, 0.9)
        && near(scalar_back.sheen.color_factor.y, 0.4)
        && near(scalar_back.sheen.color_factor.z, 0.2));
    assert(near(scalar_back.sheen.roughness_factor, 0.0));
    assert(scalar_back.sheen.color_texture.source == -1 && scalar_back.sheen.color_texture.sampler == -1);
    assert(scalar_back.sheen.roughness_texture.source == -1);

    Material rough_back = stream.gltf.materials[m_rough];
    assert(rough_back.has_sheen());
    assert(near(rough_back.sheen.color_factor.x, 0.0)
        && near(rough_back.sheen.color_factor.y, 0.0)
        && near(rough_back.sheen.color_factor.z, 0.0));
    assert(near(rough_back.sheen.roughness_factor, 1.0));

    Material tex_back = stream.gltf.materials[m_tex];
    assert(tex_back.has_sheen());
    assert(near(tex_back.sheen.color_factor.x, 1.0) && near(tex_back.sheen.color_factor.z, 0.6));
    assert(near(tex_back.sheen.roughness_factor, 0.35));
    assert(tex_back.sheen.color_texture.source == (int)sheen_img);
    assert(tex_back.sheen.color_texture.sampler == (int)sheen_samp);
    assert(near(tex_back.sheen.color_texture.offset.x, 0.25) && near(tex_back.sheen.color_texture.offset.y, 0.5));
    assert(near(tex_back.sheen.color_texture.scale.x, 2.0) && near(tex_back.sheen.color_texture.scale.y, 3.0));
    assert(near(tex_back.sheen.color_texture.rotation, 0.5));
    assert(tex_back.sheen.roughness_texture.source == (int)sheen_img);
    assert(tex_back.sheen.roughness_texture.sampler == (int)sheen_samp);
    assert(near(tex_back.sheen.roughness_texture.offset.x, 0.1) && near(tex_back.sheen.roughness_texture.scale.x, 4.0));

    // load_material_images loads sheen image data on demand.
    stream.load_material_images(m_tex)!!;
    char[] loaded = stream.get_image_data(sheen_img)!!;
    assert(loaded.len == 4 && loaded[0] == 10 && loaded[3] == 40);
}

fn void test_write_clearcoat_scalar_and_textured() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] cc_bytes = { 1, 2, 3 };
    char[3] cc_norm_bytes = { 4, 5, 6 };
    uint cc_img = builder.add_image("cc_rg", cc_bytes[..], ImageType.IMAGE_PNG);
    uint cc_norm_img = builder.add_image("cc_norm", cc_norm_bytes[..], ImageType.IMAGE_PNG);
    uint cc_tex = builder.add_texture(cc_img);
    uint cc_norm_tex = builder.add_texture(cc_norm_img);

    // Scalar-only clearcoat (integer factor 1, roughness default 0 omitted).
    uint m_scalar = builder.add_material("lacquer");
    builder.set_material_clearcoat(m_scalar, factor: 1.0);

    // Textured clearcoat with shared factor+roughness texture, transformed normal map, and non-default scale.
    WriteTextureRef norm_ref = gltf::texture_ref((int)cc_norm_tex);
    norm_ref.offset = { 0.5, -0.25 };
    norm_ref.scale = { 3, 3 };
    norm_ref.rotation = 0.25;

    uint m_tex = builder.add_material("car_paint");
    builder.set_material_clearcoat(
        m_tex,
        factor: 0.85,
        texture: gltf::texture_ref((int)cc_tex),
        roughness_factor: 0.15,
        roughness_texture: gltf::texture_ref((int)cc_tex),
        normal_texture: norm_ref,
        normal_scale: 0.65
    );

    // Default normal_scale (1.0) omitted; integer normal_scale (2.0) preserved via @num.
    uint m_norm_default = builder.add_material("coat_norm_default");
    builder.set_material_clearcoat(m_norm_default, factor: 0.5, normal_texture: gltf::texture_ref((int)cc_norm_tex));

    uint m_norm_int = builder.add_material("coat_norm_int");
    builder.set_material_clearcoat(
        m_norm_int, factor: 0.5, normal_texture: gltf::texture_ref((int)cc_norm_tex), normal_scale: 2.0
    );

    assert(builder.any_texture_transform());
    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(text.contains(`"clearcoatFactor":1`));
    assert(count_of(text, `"clearcoatRoughnessFactor"`) == 1, "only m_tex has non-zero clearcoat roughness");
    assert(text.contains(`"scale":0.6`));
    assert(text.contains(`"scale":2`));
    assert(text.contains(`"clearcoatNormalTexture":{"index":1}`), "default normal_scale 1.0 is omitted");
    assert(text.contains(`"KHR_materials_clearcoat"`));
    assert(text.contains(`"KHR_texture_transform"`));
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material scalar_back = stream.gltf.materials[m_scalar];
    assert(scalar_back.has_clearcoat());
    assert(near(scalar_back.clearcoat.factor, 1.0));
    assert(near(scalar_back.clearcoat.roughness_factor, 0.0));
    assert(near(scalar_back.clearcoat.normal_scale, 1.0));
    assert(scalar_back.clearcoat.texture.source == -1);
    assert(scalar_back.clearcoat.roughness_texture.source == -1);
    assert(scalar_back.clearcoat.normal_texture.source == -1);

    Material tex_back = stream.gltf.materials[m_tex];
    assert(tex_back.has_clearcoat());
    assert(near(tex_back.clearcoat.factor, 0.85));
    assert(near(tex_back.clearcoat.roughness_factor, 0.15));
    assert(tex_back.clearcoat.texture.source == (int)cc_img);
    assert(tex_back.clearcoat.roughness_texture.source == (int)cc_img);
    assert(tex_back.clearcoat.normal_texture.source == (int)cc_norm_img);
    assert(near(tex_back.clearcoat.normal_scale, 0.65));
    assert(near(tex_back.clearcoat.normal_texture.offset.x, 0.5)
        && near(tex_back.clearcoat.normal_texture.offset.y, -0.25));
    assert(near(tex_back.clearcoat.normal_texture.scale.x, 3.0)
        && near(tex_back.clearcoat.normal_texture.rotation, 0.25));

    assert(near(stream.gltf.materials[m_norm_default].clearcoat.normal_scale, 1.0));
    assert(near(stream.gltf.materials[m_norm_int].clearcoat.normal_scale, 2.0));

    // load_material_images loads clearcoat textures on demand.
    stream.load_material_images(m_tex)!!;
    char[] cc_loaded = stream.get_image_data(cc_img)!!;
    char[] norm_loaded = stream.get_image_data(cc_norm_img)!!;
    assert(cc_loaded.len == 3 && cc_loaded[0] == 1);
    assert(norm_loaded.len == 3 && norm_loaded[0] == 4);
}

fn void test_write_unlit_and_exclusivity() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] bytes = { 7, 8, 9 };
    uint tex = builder.add_texture(builder.add_image("t", bytes[..], ImageType.IMAGE_PNG));
    WriteTextureRef transformed = gltf::texture_ref((int)tex);
    transformed.scale = { 5, 5 };

    uint mat = builder.add_material("ui_quad", base_color: { 0.2, 0.6, 1.0, 1.0 });
    builder.set_material_sheen(mat, color_factor: { 0.5, 0.5, 0.5 }, color_texture: transformed, roughness_factor: 0.4);
    builder.set_material_clearcoat(mat, factor: 0.9, normal_texture: transformed, normal_scale: 0.5);
    builder.set_material_ior(mat, 1.33);
    builder.set_material_unlit(mat);
    builder.add_root(builder.add_node("root"));

    // Unlit skips sheen, clearcoat, ior — so their transformed textures are not emitted either.
    assert(!builder.any_texture_transform(), "skipped sheen/clearcoat transforms must not declare KHR_texture_transform");

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(text.contains(`"KHR_materials_unlit":{}`));
    assert(count_of(text, `"KHR_materials_unlit"`) == 2, "declared once and used once");
    assert(!text.contains(`"KHR_materials_sheen"`));
    assert(!text.contains(`"KHR_materials_clearcoat"`));
    assert(!text.contains(`"KHR_materials_ior"`));
    assert(!text.contains(`"KHR_texture_transform"`));
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material back = stream.gltf.materials[mat];
    assert(back.is_unlit());
    assert(!back.has_sheen());
    assert(!back.has_clearcoat());
    assert(!back.has_ior && near(back.ior, 1.5));

    // Clearing unlit re-enables sheen, clearcoat, ior, and their texture transforms.
    builder.set_material_unlit(mat, false);
    assert(builder.any_texture_transform());
    DString lit_json = builder.to_json(mem);
    defer lit_json.free();
    String lit_text = lit_json.str_view();
    assert(!lit_text.contains(`"KHR_materials_unlit"`));
    assert(lit_text.contains(`"KHR_materials_sheen"`));
    assert(lit_text.contains(`"KHR_materials_clearcoat"`));
    assert(lit_text.contains(`"KHR_materials_ior"`));
    assert(lit_text.contains(`"KHR_texture_transform"`));
}

fn void test_write_combined_material_extensions() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] bytes = { 1, 2, 3 };
    uint tex = builder.add_texture(builder.add_image("map", bytes[..], ImageType.IMAGE_PNG));

    // Material 0: emissive_strength + ior + sheen + clearcoat + CUSTOM_materials_layers together.
    uint m_all = builder.add_material("layered_coat");
    builder.set_material_maps(m_all, emissive_factor: { 0.5, 0.2, 0.1 });
    builder.set_material_emissive_strength(m_all, 3.0);
    builder.set_material_ior(m_all, 1.6);
    builder.set_material_sheen(m_all, color_factor: { 0.4, 0.3, 0.2 }, roughness_factor: 0.6);
    builder.set_material_clearcoat(m_all, factor: 0.7, texture: gltf::texture_ref((int)tex), roughness_factor: 0.2);
    uint stack = builder.add_material_layers(m_all);
    builder.add_layer(stack, gltf::material_layer("dust"));

    // Material 1: unlit + emissive_strength + CUSTOM_materials_layers.
    uint m_unlit = builder.add_material("unlit_layered");
    builder.set_material_unlit(m_unlit);
    builder.set_material_emissive_strength(m_unlit, 2.5);
    uint stack2 = builder.add_material_layers(m_unlit);
    builder.add_layer(stack2, gltf::material_layer("decal"));

    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(text.contains(`"CUSTOM_materials_layers"`));
    assert(text.contains(`"KHR_materials_emissive_strength"`));
    assert(text.contains(`"KHR_materials_sheen"`));
    assert(text.contains(`"KHR_materials_clearcoat"`));
    assert(text.contains(`"KHR_materials_ior"`));
    assert(text.contains(`"KHR_materials_unlit"`));
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material* all_back = stream.gltf.materials.get_ref(m_all);
    assert(near(all_back.emissiveStrength, 3.0));
    assert(all_back.has_ior && near(all_back.ior, 1.6));
    assert(all_back.has_sheen() && near(all_back.sheen.color_factor.x, 0.4)
        && near(all_back.sheen.roughness_factor, 0.6));
    assert(all_back.has_clearcoat() && near(all_back.clearcoat.factor, 0.7)
        && all_back.clearcoat.texture.source == 0 && near(all_back.clearcoat.roughness_factor, 0.2));
    assert(!all_back.is_unlit());
    assert(all_back.has_layers() && all_back.layers_ext.layers[0].name == "dust");

    Material* unlit_back = stream.gltf.materials.get_ref(m_unlit);
    assert(unlit_back.is_unlit());
    assert(near(unlit_back.emissiveStrength, 2.5));
    assert(unlit_back.has_layers() && unlit_back.layers_ext.layers[0].name == "decal");
}

fn void test_pbr_ext_defaults_omit_extensions() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint m_plain = builder.add_material("plain");
    uint m_defaults = builder.add_material("explicit_defaults");
    builder.set_material_emissive_strength(m_defaults, 1.0);
    builder.set_material_ior(m_defaults, 1.5);
    builder.set_material_unlit(m_defaults, false);
    builder.set_material_dispersion(m_defaults, 0.0);
    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(!text.contains(`"extensions"`));
    assert(!text.contains(`"extensionsUsed"`));
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    for (uint i = 0; i < 2; i++) {
        Material m = stream.gltf.materials[i];
        assert(near(m.emissiveStrength, 1.0));
        assert(!m.has_ior && near(m.ior, 1.5));
        assert(!m.is_unlit());
        assert(!m.has_sheen() && m.sheen.color_texture.source == -1 && m.sheen.roughness_texture.source == -1);
        assert(!m.has_clearcoat() && m.clearcoat.texture.source == -1
            && m.clearcoat.roughness_texture.source == -1
            && m.clearcoat.normal_texture.source == -1
            && near(m.clearcoat.normal_scale, 1.0));
        assert(!m.has_anisotropy() && near(m.anisotropy.strength, 0.0)
            && near(m.anisotropy.rotation, 0.0) && m.anisotropy.texture.source == -1);
        assert(!m.has_specular() && near(m.specular.factor, 1.0)
            && near(m.specular.color_factor.x, 1.0) && near(m.specular.color_factor.y, 1.0)
            && near(m.specular.color_factor.z, 1.0)
            && m.specular.color_texture.source == -1 && m.specular.texture.source == -1);
        assert(!m.has_transmission() && near(m.transmission.factor, 0.0)
            && m.transmission.texture.source == -1);
        assert(!m.has_volume() && near(m.volume.thickness_factor, 0.0)
            && near(m.volume.attenuation_distance, 0.0)
            && near(m.volume.attenuation_color.x, 1.0) && near(m.volume.attenuation_color.y, 1.0)
            && near(m.volume.attenuation_color.z, 1.0)
            && m.volume.thickness_texture.source == -1);
        assert(!m.has_dispersion && !m.is_dispersive() && near(m.dispersion, 0.0));
    }
    assert(m_plain == 0 && m_defaults == 1);
}

// --- Khronos PBR material extensions (Phase 2) ---

fn void test_write_anisotropy_scalar_and_textured() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[4] aniso_bytes = { 12, 34, 56, 78 };
    uint aniso_img = builder.add_image("aniso_rgb", aniso_bytes[..], ImageType.IMAGE_PNG);
    uint aniso_samp = builder.add_texture_sampler(mag: LINEAR, wrap_s: MIRRORED_REPEAT);
    uint aniso_tex = builder.add_texture(aniso_img, sampler: (int)aniso_samp);

    // Scalar strength only: default rotation 0.0 omitted.
    uint m_scalar = builder.add_material("brushed_steel");
    builder.set_material_anisotropy(m_scalar, strength: 0.75);

    // Integer strength + integer rotation to verify @num handles JSON integers.
    uint m_int = builder.add_material("turned_brass");
    builder.set_material_anisotropy(m_int, strength: 1.0, rotation: 2.0);

    // All-default enabled anisotropy emits empty object and reads back present.
    uint m_empty = builder.add_material("aniso_empty");
    builder.set_material_anisotropy(m_empty);

    // Textured anisotropy with negative rotation and KHR_texture_transform.
    WriteTextureRef tex_ref = gltf::texture_ref((int)aniso_tex);
    tex_ref.offset = { 0.25, -0.5 };
    tex_ref.scale = { 2, 4 };
    tex_ref.rotation = 0.75;

    uint m_tex = builder.add_material("radial_metal");
    builder.set_material_anisotropy(m_tex, strength: 0.6, rotation: -1.25, texture: tex_ref);

    assert(builder.any_texture_transform(), "transformed anisotropy texture must trigger KHR_texture_transform");
    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(count_of(text, `"KHR_materials_anisotropy"`) == 5, "declared once + 4 materials");
    assert(text.contains(`"KHR_texture_transform"`));
    assert(text.contains(`"KHR_materials_anisotropy":{}`));
    assert(count_of(text, `"anisotropyStrength"`) == 3, "m_empty omits default strength 0");
    assert(count_of(text, `"anisotropyRotation"`) == 2, "m_scalar and m_empty omit default rotation 0");
    assert(text.contains(`"anisotropyStrength":1`));
    assert(text.contains(`"anisotropyRotation":2`));
    assert(count_of(text, `"anisotropyTexture"`) == 1);
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material scalar_back = stream.gltf.materials[m_scalar];
    assert(scalar_back.has_anisotropy());
    assert(near(scalar_back.anisotropy.strength, 0.75));
    assert(near(scalar_back.anisotropy.rotation, 0.0));
    assert(scalar_back.anisotropy.texture.source == -1 && scalar_back.anisotropy.texture.sampler == -1);

    Material int_back = stream.gltf.materials[m_int];
    assert(int_back.has_anisotropy());
    assert(near(int_back.anisotropy.strength, 1.0));
    assert(near(int_back.anisotropy.rotation, 2.0));

    Material empty_back = stream.gltf.materials[m_empty];
    assert(empty_back.has_anisotropy());
    assert(near(empty_back.anisotropy.strength, 0.0) && near(empty_back.anisotropy.rotation, 0.0));
    assert(empty_back.anisotropy.texture.source == -1);

    Material tex_back = stream.gltf.materials[m_tex];
    assert(tex_back.has_anisotropy());
    assert(near(tex_back.anisotropy.strength, 0.6));
    assert(near(tex_back.anisotropy.rotation, -1.25));
    assert(tex_back.anisotropy.texture.source == (int)aniso_img);
    assert(tex_back.anisotropy.texture.sampler == (int)aniso_samp);
    assert(near(tex_back.anisotropy.texture.offset.x, 0.25) && near(tex_back.anisotropy.texture.offset.y, -0.5));
    assert(near(tex_back.anisotropy.texture.scale.x, 2.0) && near(tex_back.anisotropy.texture.scale.y, 4.0));
    assert(near(tex_back.anisotropy.texture.rotation, 0.75));

    stream.load_material_images(m_tex)!!;
    char[] loaded = stream.get_image_data(aniso_img)!!;
    assert(loaded.len == 4 && loaded[0] == 12 && loaded[3] == 78);
}

fn void test_write_specular_scalar_and_textured() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[4] shared_bytes = { 21, 22, 23, 24 };
    char[3] factor_bytes = { 31, 32, 33 };
    uint shared_img = builder.add_image("spec_rgba", shared_bytes[..], ImageType.IMAGE_PNG);
    uint factor_img = builder.add_image("spec_a", factor_bytes[..], ImageType.IMAGE_PNG);
    uint samp = builder.add_texture_sampler(mag: NEAREST, wrap_s: CLAMP_TO_EDGE);
    uint shared_tex = builder.add_texture(shared_img, sampler: (int)samp);
    uint factor_tex = builder.add_texture(factor_img);

    // Factor-only specular (integer 0): default white color_factor {1,1,1} omitted.
    uint m_zero = builder.add_material("matte_plastic");
    builder.set_material_specular(m_zero, factor: 0.0);

    // Color-only specular with HDR component > 1.0: default factor 1.0 omitted.
    uint m_color = builder.add_material("tinted_spec");
    builder.set_material_specular(m_color, color_factor: { 2.0, 0.5, 0.0 });

    // Shared RGBA texture for both color_texture and texture, each with its own transform.
    WriteTextureRef color_ref = gltf::texture_ref((int)shared_tex);
    color_ref.offset = { 0.1, 0.2 };
    color_ref.scale = { 2, 3 };
    color_ref.rotation = 0.5;

    WriteTextureRef fac_ref = gltf::texture_ref((int)shared_tex);
    fac_ref.offset = { 0.3, 0.4 };
    fac_ref.scale = { 4, 5 };

    uint m_shared = builder.add_material("shared_spec");
    builder.set_material_specular(
        m_shared,
        factor: 0.65,
        texture: fac_ref,
        color_factor: { 0.9, 0.7, 0.5 },
        color_texture: color_ref
    );

    // Separate images for color_texture and texture so load_material_images loads both.
    uint m_sep = builder.add_material("separate_spec");
    builder.set_material_specular(
        m_sep,
        factor: 0.8,
        texture: gltf::texture_ref((int)factor_tex),
        color_factor: { 1.0, 0.9, 0.8 },
        color_texture: gltf::texture_ref((int)shared_tex)
    );

    assert(builder.any_texture_transform(), "transformed specular textures must trigger KHR_texture_transform");
    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(count_of(text, `"KHR_materials_specular"`) == 5, "declared once + 4 materials");
    assert(text.contains(`"KHR_texture_transform"`));
    assert(text.contains(`"specularFactor":0`));
    assert(count_of(text, `"specularFactor"`) == 3, "m_color omits default factor 1.0");
    assert(count_of(text, `"specularColorFactor"`) == 3, "m_zero omits default {1,1,1}");
    assert(count_of(text, `"specularTexture"`) == 2);
    assert(count_of(text, `"specularColorTexture"`) == 2);
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material zero_back = stream.gltf.materials[m_zero];
    assert(zero_back.has_specular());
    assert(near(zero_back.specular.factor, 0.0));
    assert(near(zero_back.specular.color_factor.x, 1.0)
        && near(zero_back.specular.color_factor.y, 1.0)
        && near(zero_back.specular.color_factor.z, 1.0));
    assert(zero_back.specular.color_texture.source == -1 && zero_back.specular.texture.source == -1);

    Material color_back = stream.gltf.materials[m_color];
    assert(color_back.has_specular());
    assert(near(color_back.specular.factor, 1.0));
    assert(near(color_back.specular.color_factor.x, 2.0)
        && near(color_back.specular.color_factor.y, 0.5)
        && near(color_back.specular.color_factor.z, 0.0));
    assert(color_back.specular.color_texture.source == -1 && color_back.specular.texture.source == -1);

    Material shared_back = stream.gltf.materials[m_shared];
    assert(shared_back.has_specular());
    assert(near(shared_back.specular.factor, 0.65));
    assert(near(shared_back.specular.color_factor.x, 0.9)
        && near(shared_back.specular.color_factor.y, 0.7)
        && near(shared_back.specular.color_factor.z, 0.5));
    assert(shared_back.specular.color_texture.source == (int)shared_img);
    assert(shared_back.specular.color_texture.sampler == (int)samp);
    assert(near(shared_back.specular.color_texture.offset.x, 0.1)
        && near(shared_back.specular.color_texture.offset.y, 0.2));
    assert(near(shared_back.specular.color_texture.scale.x, 2.0)
        && near(shared_back.specular.color_texture.scale.y, 3.0));
    assert(near(shared_back.specular.color_texture.rotation, 0.5));
    assert(shared_back.specular.texture.source == (int)shared_img);
    assert(shared_back.specular.texture.sampler == (int)samp);
    assert(near(shared_back.specular.texture.offset.x, 0.3)
        && near(shared_back.specular.texture.scale.y, 5.0));

    stream.load_material_images(m_sep)!!;
    char[] loaded_color = stream.get_image_data(shared_img)!!;
    char[] loaded_factor = stream.get_image_data(factor_img)!!;
    assert(loaded_color.len == 4 && loaded_color[0] == 21);
    assert(loaded_factor.len == 3 && loaded_factor[0] == 31);
}

fn void test_write_transmission_scalar_and_textured() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] trans_bytes = { 41, 42, 43 };
    uint trans_img = builder.add_image("trans_r", trans_bytes[..], ImageType.IMAGE_PNG);
    uint trans_samp = builder.add_texture_sampler(wrap_s: CLAMP_TO_EDGE, wrap_t: CLAMP_TO_EDGE);
    uint trans_tex = builder.add_texture(trans_img, sampler: (int)trans_samp);

    // Scalar-only transmission (integer 1).
    uint m_clear = builder.add_material("clear_glass");
    builder.set_material_transmission(m_clear, factor: 1.0);

    // Texture-only with default factor 0.0 omitted.
    uint m_tex_def = builder.add_material("trans_default_factor");
    builder.set_material_transmission(m_tex_def, texture: gltf::texture_ref((int)trans_tex));

    // Factor + transformed texture.
    WriteTextureRef trans_ref = gltf::texture_ref((int)trans_tex);
    trans_ref.offset = { 0.5, 0.25 };
    trans_ref.scale = { 3, 2 };
    trans_ref.rotation = 0.25;

    uint m_frosted = builder.add_material("frosted_glass");
    builder.set_material_transmission(m_frosted, factor: 0.85, texture: trans_ref);

    assert(builder.any_texture_transform(), "transformed transmission texture must trigger KHR_texture_transform");
    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(count_of(text, `"KHR_materials_transmission"`) == 4, "declared once + 3 materials");
    assert(text.contains(`"KHR_texture_transform"`));
    assert(text.contains(`"transmissionFactor":1`));
    assert(count_of(text, `"transmissionFactor"`) == 2, "m_tex_def omits default factor 0.0");
    assert(count_of(text, `"transmissionTexture"`) == 2);
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material clear_back = stream.gltf.materials[m_clear];
    assert(clear_back.has_transmission());
    assert(near(clear_back.transmission.factor, 1.0));
    assert(clear_back.transmission.texture.source == -1);

    Material def_back = stream.gltf.materials[m_tex_def];
    assert(def_back.has_transmission());
    assert(near(def_back.transmission.factor, 0.0));
    assert(def_back.transmission.texture.source == (int)trans_img);

    Material frosted_back = stream.gltf.materials[m_frosted];
    assert(frosted_back.has_transmission());
    assert(near(frosted_back.transmission.factor, 0.85));
    assert(frosted_back.transmission.texture.source == (int)trans_img);
    assert(frosted_back.transmission.texture.sampler == (int)trans_samp);
    assert(near(frosted_back.transmission.texture.offset.x, 0.5)
        && near(frosted_back.transmission.texture.offset.y, 0.25));
    assert(near(frosted_back.transmission.texture.scale.x, 3.0)
        && near(frosted_back.transmission.texture.scale.y, 2.0));
    assert(near(frosted_back.transmission.texture.rotation, 0.25));

    stream.load_material_images(m_frosted)!!;
    char[] loaded = stream.get_image_data(trans_img)!!;
    assert(loaded.len == 3 && loaded[0] == 41 && loaded[2] == 43);
}

fn void test_write_volume_scalar_and_textured() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] thick_bytes = { 51, 52, 53 };
    uint thick_img = builder.add_image("thick_g", thick_bytes[..], ImageType.IMAGE_PNG);
    uint thick_samp = builder.add_texture_sampler(mag: LINEAR, wrap_t: MIRRORED_REPEAT);
    uint thick_tex = builder.add_texture(thick_img, sampler: (int)thick_samp);

    // Attenuation distance <= 0 (0, negative, and +inf) must be omitted as +infinity.
    uint m_inf_zero = builder.add_material("vol_inf_zero");
    builder.set_material_volume(m_inf_zero, thickness_factor: 0.05, attenuation_distance: 0.0);

    uint m_inf_neg = builder.add_material("vol_inf_neg");
    builder.set_material_volume(
        m_inf_neg, thickness_factor: 0.1, attenuation_distance: -2.0, attenuation_color: { 0.8, 0.9, 1.0 }
    );

    uint m_inf_nonfinite = builder.add_material("vol_inf_nonfinite");
    builder.set_material_volume(m_inf_nonfinite, thickness_factor: 2.0, attenuation_distance: float::inf);

    // Full textured volume with integer attenuation_distance and KHR_texture_transform.
    WriteTextureRef thick_ref = gltf::texture_ref((int)thick_tex);
    thick_ref.offset = { -0.25, 0.5 };
    thick_ref.scale = { 2, 2 };
    thick_ref.rotation = 0.5;

    uint m_emerald = builder.add_material("emerald");
    builder.set_material_volume(
        m_emerald,
        thickness_factor: 0.35,
        thickness_texture: thick_ref,
        attenuation_distance: 5.0,
        attenuation_color: { 0.1, 0.85, 0.4 }
    );

    assert(builder.any_texture_transform(), "transformed volume thickness texture must trigger KHR_texture_transform");
    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(count_of(text, `"KHR_materials_volume"`) == 5, "declared once + 4 materials");
    assert(text.contains(`"KHR_texture_transform"`));
    assert(text.contains(`"thicknessFactor":2`));
    assert(text.contains(`"attenuationDistance":5`));
    assert(count_of(text, `"attenuationDistance"`) == 1, "zero, negative, and +inf attenuationDistance must be omitted");
    assert(count_of(text, `"attenuationColor"`) == 2, "default white attenuationColor {1,1,1} must be omitted");
    assert(count_of(text, `"thicknessTexture"`) == 1);
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material inf_zero_back = stream.gltf.materials[m_inf_zero];
    assert(inf_zero_back.has_volume());
    assert(near(inf_zero_back.volume.thickness_factor, 0.05));
    assert(near(inf_zero_back.volume.attenuation_distance, 0.0));
    assert(near(inf_zero_back.volume.attenuation_color.x, 1.0)
        && near(inf_zero_back.volume.attenuation_color.y, 1.0)
        && near(inf_zero_back.volume.attenuation_color.z, 1.0));
    assert(inf_zero_back.volume.thickness_texture.source == -1);

    Material inf_neg_back = stream.gltf.materials[m_inf_neg];
    assert(inf_neg_back.has_volume());
    assert(near(inf_neg_back.volume.attenuation_distance, 0.0));
    assert(near(inf_neg_back.volume.attenuation_color.x, 0.8)
        && near(inf_neg_back.volume.attenuation_color.y, 0.9)
        && near(inf_neg_back.volume.attenuation_color.z, 1.0));

    Material inf_nf_back = stream.gltf.materials[m_inf_nonfinite];
    assert(inf_nf_back.has_volume());
    assert(near(inf_nf_back.volume.thickness_factor, 2.0));
    assert(near(inf_nf_back.volume.attenuation_distance, 0.0));

    Material emerald_back = stream.gltf.materials[m_emerald];
    assert(emerald_back.has_volume());
    assert(near(emerald_back.volume.thickness_factor, 0.35));
    assert(near(emerald_back.volume.attenuation_distance, 5.0));
    assert(near(emerald_back.volume.attenuation_color.x, 0.1)
        && near(emerald_back.volume.attenuation_color.y, 0.85)
        && near(emerald_back.volume.attenuation_color.z, 0.4));
    assert(emerald_back.volume.thickness_texture.source == (int)thick_img);
    assert(emerald_back.volume.thickness_texture.sampler == (int)thick_samp);
    assert(near(emerald_back.volume.thickness_texture.offset.x, -0.25)
        && near(emerald_back.volume.thickness_texture.offset.y, 0.5));
    assert(near(emerald_back.volume.thickness_texture.scale.x, 2.0)
        && near(emerald_back.volume.thickness_texture.rotation, 0.5));

    stream.load_material_images(m_emerald)!!;
    char[] loaded = stream.get_image_data(thick_img)!!;
    assert(loaded.len == 3 && loaded[0] == 51 && loaded[2] == 53);
}

fn void test_write_dispersion_round_trip() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    uint m_diamond = builder.add_material("diamond");
    builder.set_material_ior(m_diamond, 2.417);
    builder.set_material_dispersion(m_diamond, 0.36);

    uint m_int = builder.add_material("prism_int");
    builder.set_material_dispersion(m_int, 1.0);

    uint m_zero = builder.add_material("no_dispersion");
    builder.set_material_dispersion(m_zero, 0.0);

    uint m_plain = builder.add_material("plain");
    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(text.contains(`"dispersion":0.36`));
    assert(text.contains(`"dispersion":1}`));
    assert(!text.contains(`"dispersion":0}`), "default dispersion 0.0 must omit KHR_materials_dispersion");
    assert(count_of(text, `"KHR_materials_dispersion"`) == 3, "declared once + 2 non-zero materials");
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material diamond_back = stream.gltf.materials[m_diamond];
    assert(diamond_back.has_dispersion && diamond_back.is_dispersive());
    assert(near(diamond_back.dispersion, 0.36));

    Material int_back = stream.gltf.materials[m_int];
    assert(int_back.has_dispersion && int_back.is_dispersive());
    assert(near(int_back.dispersion, 1.0));

    Material zero_back = stream.gltf.materials[m_zero];
    assert(!zero_back.has_dispersion && !zero_back.is_dispersive() && near(zero_back.dispersion, 0.0));

    Material plain_back = stream.gltf.materials[m_plain];
    assert(!plain_back.has_dispersion && !plain_back.is_dispersive() && near(plain_back.dispersion, 0.0));

    // Parsing an explicit empty KHR_materials_dispersion object sets has_dispersion
    // while keeping dispersion = 0.0 and is_dispersive() = false.
    String raw = `{"asset":{"version":"2.0"},"materials":[{"name":"empty_disp","extensions":{"KHR_materials_dispersion":{}}}]}`;
    file::save("test/out_empty_disp.gltf", raw)!!;
    defer (void)file::delete("test/out_empty_disp.gltf");
    GltfStream raw_stream = gltf::open("test/out_empty_disp.gltf")!!;
    defer raw_stream.close();
    Material raw_mat = raw_stream.gltf.materials[0];
    assert(raw_mat.has_dispersion && !raw_mat.is_dispersive() && near(raw_mat.dispersion, 0.0));
}

fn void test_write_phase2_unlit_exclusivity() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] bytes = { 9, 10, 11 };
    uint tex = builder.add_texture(builder.add_image("p2", bytes[..], ImageType.IMAGE_PNG));
    WriteTextureRef transformed = gltf::texture_ref((int)tex);
    transformed.scale = { 4, 4 };

    uint mat = builder.add_material("unlit_phase2");
    builder.set_material_anisotropy(mat, strength: 0.7, rotation: 0.5, texture: transformed);
    builder.set_material_specular(
        mat, factor: 0.5, texture: transformed, color_factor: { 0.8, 0.6, 0.4 }, color_texture: transformed
    );
    builder.set_material_transmission(mat, factor: 0.9, texture: transformed);
    builder.set_material_volume(
        mat, thickness_factor: 0.5, thickness_texture: transformed,
        attenuation_distance: 1.5, attenuation_color: { 0.4, 0.8, 0.9 }
    );
    builder.set_material_dispersion(mat, 0.5);
    builder.set_material_unlit(mat);
    builder.add_root(builder.add_node("root"));

    // Unlit skips all 5 Phase 2 extensions — so their transformed textures are not emitted either.
    assert(!builder.any_texture_transform(), "skipped Phase 2 transforms must not declare KHR_texture_transform");

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(text.contains(`"KHR_materials_unlit":{}`));
    assert(!text.contains(`"KHR_materials_anisotropy"`));
    assert(!text.contains(`"KHR_materials_specular"`));
    assert(!text.contains(`"KHR_materials_transmission"`));
    assert(!text.contains(`"KHR_materials_volume"`));
    assert(!text.contains(`"KHR_materials_dispersion"`));
    assert(!text.contains(`"KHR_texture_transform"`));
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material back = stream.gltf.materials[mat];
    assert(back.is_unlit());
    assert(!back.has_anisotropy());
    assert(!back.has_specular());
    assert(!back.has_transmission());
    assert(!back.has_volume());
    assert(!back.has_dispersion && !back.is_dispersive());

    // Clearing unlit re-enables all 5 Phase 2 extensions and KHR_texture_transform.
    builder.set_material_unlit(mat, false);
    assert(builder.any_texture_transform());
    DString lit_json = builder.to_json(mem);
    defer lit_json.free();
    String lit_text = lit_json.str_view();
    assert(!lit_text.contains(`"KHR_materials_unlit"`));
    assert(lit_text.contains(`"KHR_materials_anisotropy"`));
    assert(lit_text.contains(`"KHR_materials_specular"`));
    assert(lit_text.contains(`"KHR_materials_transmission"`));
    assert(lit_text.contains(`"KHR_materials_volume"`));
    assert(lit_text.contains(`"KHR_materials_dispersion"`));
    assert(lit_text.contains(`"KHR_texture_transform"`));
}

fn void test_write_combined_phase1_and_phase2_material_extensions() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] bytes = { 61, 62, 63 };
    uint img = builder.add_image("shared_map", bytes[..], ImageType.IMAGE_PNG);
    uint tex = builder.add_texture(img);
    WriteTextureRef ref = gltf::texture_ref((int)tex);

    // One material carrying every Khronos PBR extension + CUSTOM_materials_layers.
    uint mat = builder.add_material("crystal_coat", metallic: 0.0, roughness: 0.05);
    builder.set_material_maps(mat, emissive_factor: { 0.1, 0.2, 0.3 });
    builder.set_material_emissive_strength(mat, 2.0);
    builder.set_material_ior(mat, 1.52);
    builder.set_material_sheen(mat, color_factor: { 0.3, 0.4, 0.5 }, roughness_factor: 0.4);
    builder.set_material_clearcoat(mat, factor: 0.5, roughness_factor: 0.1);
    builder.set_material_anisotropy(mat, strength: 0.4, rotation: 0.785, texture: ref);
    builder.set_material_specular(mat, factor: 0.9, texture: ref, color_factor: { 0.95, 0.9, 1.0 }, color_texture: ref);
    builder.set_material_transmission(mat, factor: 0.95, texture: ref);
    builder.set_material_volume(
        mat, thickness_factor: 0.15, thickness_texture: ref,
        attenuation_distance: 0.8, attenuation_color: { 0.7, 0.95, 0.85 }
    );
    builder.set_material_dispersion(mat, 0.45);
    uint stack = builder.add_material_layers(mat);
    builder.add_layer(stack, gltf::material_layer("frost"));

    builder.add_root(builder.add_node("root"));

    DString json = builder.to_json(mem);
    defer json.free();
    String text = json.str_view();
    assert(count_of(text, `"KHR_materials_emissive_strength"`) == 2);
    assert(count_of(text, `"KHR_materials_ior"`) == 2);
    assert(count_of(text, `"KHR_materials_sheen"`) == 2);
    assert(count_of(text, `"KHR_materials_clearcoat"`) == 2);
    assert(count_of(text, `"KHR_materials_anisotropy"`) == 2);
    assert(count_of(text, `"KHR_materials_specular"`) == 2);
    assert(count_of(text, `"KHR_materials_transmission"`) == 2);
    assert(count_of(text, `"KHR_materials_volume"`) == 2);
    assert(count_of(text, `"KHR_materials_dispersion"`) == 2);
    assert(count_of(text, `"CUSTOM_materials_layers"`) == 2);
    assert(!text.contains(`"extensionsRequired"`));

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    Material* back = stream.gltf.materials.get_ref(mat);
    assert(near(back.emissiveStrength, 2.0));
    assert(back.has_ior && near(back.ior, 1.52));
    assert(back.has_sheen() && near(back.sheen.color_factor.y, 0.4) && near(back.sheen.roughness_factor, 0.4));
    assert(back.has_clearcoat() && near(back.clearcoat.factor, 0.5) && near(back.clearcoat.roughness_factor, 0.1));
    assert(back.has_anisotropy() && near(back.anisotropy.strength, 0.4)
        && near(back.anisotropy.rotation, 0.785) && back.anisotropy.texture.source == (int)img);
    assert(back.has_specular() && near(back.specular.factor, 0.9)
        && near(back.specular.color_factor.x, 0.95) && near(back.specular.color_factor.y, 0.9)
        && near(back.specular.color_factor.z, 1.0)
        && back.specular.texture.source == (int)img && back.specular.color_texture.source == (int)img);
    assert(back.has_transmission() && near(back.transmission.factor, 0.95)
        && back.transmission.texture.source == (int)img);
    assert(back.has_volume() && near(back.volume.thickness_factor, 0.15)
        && near(back.volume.attenuation_distance, 0.8)
        && near(back.volume.attenuation_color.x, 0.7) && near(back.volume.attenuation_color.y, 0.95)
        && near(back.volume.attenuation_color.z, 0.85)
        && back.volume.thickness_texture.source == (int)img);
    assert(back.has_dispersion && back.is_dispersive() && near(back.dispersion, 0.45));
    assert(back.has_layers() && back.layers_ext.layers[0].name == "frost");
}

fn void test_normalized_accessor_round_trip() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[12] color_bytes = { 255, 128, 0, 255,  0, 255, 128, 255,  64, 64, 64, 255 };
    Vec3[3] positions = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };

    uint pos_acc = builder.add_positions(positions[..]);
    uint view_norm = builder.add_view(color_bytes[..], gltf::ARRAY_BUFFER_TARGET);
    uint norm_acc = builder.add_accessor(view_norm, DataType.CHAR, AccessorType.VEC4, 3, normalized: true);
    uint view_raw = builder.add_view(color_bytes[..], gltf::ARRAY_BUFFER_TARGET);
    uint raw_acc = builder.add_accessor(view_raw, DataType.CHAR, AccessorType.VEC4, 3, normalized: false);

    WriteAttribute[3] attrs = {
        { .name = "POSITION", .accessor = pos_acc },
        { .name = "COLOR_0", .accessor = norm_acc },
        { .name = "COLOR_1", .accessor = raw_acc },
    };
    uint mesh = builder.add_mesh("Colored");
    builder.add_primitive(mesh, attrs[..]);
    builder.add_root(builder.add_node("Colored", mesh: (int)mesh));

    DString json = builder.to_json(mem);
    defer json.free();
    assert(count_of(json.str_view(), `"normalized":true`) == 1);

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();

    assert(!stream.gltf.accessors[pos_acc].normalize);
    assert(stream.gltf.accessors[norm_acc].normalize, `"normalized":true must parse into Accessor.normalize`);
    assert(!stream.gltf.accessors[raw_acc].normalize);

    VertexLayout layout = stream.gltf.primitive_layout(stream.gltf.meshes[0].primitives[0]);
    bool saw_norm = false;
    bool saw_raw = false;
    for (uint i = 0; i < layout.attribute_count; i++) {
        if (layout.attributes[i].name == "COLOR_0") {
            assert(layout.attributes[i].normalized);
            saw_norm = true;
        }
        if (layout.attributes[i].name == "COLOR_1") {
            assert(!layout.attributes[i].normalized);
            saw_raw = true;
        }
    }
    assert(saw_norm && saw_raw);
}

macro bool json_array_contains(Object* arr, String needle) {
    if (!arr.is_array()) return false;
    foreach (item : arr.array) {
        if (item.is_string() && item.s == needle) return true;
    }
    return false;
}

macro usz json_array_count(Object* arr, String needle) {
    if (!arr.is_array()) return 0;
    usz count = 0;
    foreach (item : arr.array) {
        if (item.is_string() && item.s == needle) count++;
    }
    return count;
}

// KHR_animation_pointer round-trip: pointer channels, new key accessors
// (add_scalars / add_vec2_keys / add_vec4_keys), and forced emission of
// identity KHR_texture_transform and default KHR_materials_emissive_strength.
fn void test_animation_pointer_round_trip() {
    GltfBuilder builder = gltf::builder();
    defer builder.free();

    char[3] tex_bytes = { 1, 2, 3 };
    uint img = builder.add_image("vfx_map", tex_bytes[..], ImageType.IMAGE_PNG);
    uint base_tex = builder.add_texture(img);
    uint emissive_tex = builder.add_texture(img);

    // Identity texture transforms with emit_transform = true must force-emit
    // offset, scale, and rotation (even when rotation == 0) so animation pointers resolve.
    WriteTextureRef base_ref = gltf::texture_ref((int)base_tex);
    base_ref.emit_transform = true;
    WriteTextureRef emissive_ref = gltf::texture_ref((int)emissive_tex);
    emissive_ref.emit_transform = true;

    uint mat = builder.add_material("vfx_mat", base_color_texture: base_ref);
    builder.set_material_maps(mat, emissive: emissive_ref, emissive_factor: { 1.0, 0.5, 0.25 });
    builder.set_material_emissive_strength(mat, 1.0f, force_emit: true);

    Vec3[3] positions = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 } };
    uint[3] indices = { 0, 1, 2 };
    WriteAttribute[1] attrs = { { .name = "POSITION", .accessor = builder.add_positions(positions[..]) } };
    uint mesh = builder.add_mesh("Quad");
    builder.add_primitive(mesh, attrs[..], indices: (int)builder.add_indices(indices[..]), material: (int)mat);
    uint root = builder.add_node("VfxNode", mesh: (int)mesh);
    builder.add_root(root);

    float[3] times = { 0.0f, 0.5f, 1.5f };
    Vec2[3] offset_lin_keys = { { 0.0f, 0.0f }, { 0.5f, -0.25f }, { 1.0f, 0.5f } };
    Vec2[3] offset_step_keys = { { 0.0f, 0.0f }, { 0.25f, 0.25f }, { 0.5f, 0.75f } };
    float[3] rot_keys = { 0.0f, 1.5707964f, 3.1415927f };
    Vec2[3] scale_keys = { { 1.0f, 1.0f }, { 2.0f, 0.5f }, { 1.0f, 1.0f } };
    Vec4[3] color_keys = {
        { 1.0f, 1.0f, 1.0f, 1.0f },
        { 1.0f, 0.25f, 0.0f, 0.5f },
        { 0.0f, 0.0f, 0.0f, 0.0f },
    };
    float[3] emissive_keys = { 1.0f, 8.0f, 0.0f };
    Vec3[3] node_slides = { { 0.0f, 0.0f, 0.0f }, { 0.0f, 1.0f, 0.0f }, { 0.0f, 0.0f, 0.0f } };

    uint t_acc = builder.add_times(times[..]);
    uint offset_lin_acc = builder.add_vec2_keys(offset_lin_keys[..]);
    uint offset_step_acc = builder.add_vec2_keys(offset_step_keys[..]);
    uint rot_acc = builder.add_scalars(rot_keys[..]);
    uint scale_acc = builder.add_vec2_keys(scale_keys[..]);
    uint color_acc = builder.add_vec4_keys(color_keys[..]);
    uint emissive_acc = builder.add_scalars(emissive_keys[..]);
    uint slide_acc = builder.add_vectors(node_slides[..]);

    uint clip = builder.add_animation("VfxPointerClip");
    uint s_offset_lin = builder.add_sampler(clip, t_acc, offset_lin_acc, LINEAR);
    uint s_offset_step = builder.add_sampler(clip, t_acc, offset_step_acc, STEP);
    uint s_rot = builder.add_sampler(clip, t_acc, rot_acc, LINEAR);
    uint s_scale = builder.add_sampler(clip, t_acc, scale_acc, LINEAR);
    uint s_color = builder.add_sampler(clip, t_acc, color_acc, LINEAR);
    uint s_emissive = builder.add_sampler(clip, t_acc, emissive_acc, LINEAR);
    uint s_slide = builder.add_sampler(clip, t_acc, slide_acc, LINEAR);

    String[6] expected_pointers = {
        "/materials/0/pbrMetallicRoughness/baseColorTexture/extensions/KHR_texture_transform/offset",
        "/materials/0/emissiveTexture/extensions/KHR_texture_transform/offset",
        "/materials/0/pbrMetallicRoughness/baseColorTexture/extensions/KHR_texture_transform/rotation",
        "/materials/0/pbrMetallicRoughness/baseColorTexture/extensions/KHR_texture_transform/scale",
        "/materials/0/pbrMetallicRoughness/baseColorFactor",
        "/materials/0/extensions/KHR_materials_emissive_strength/emissiveStrength",
    };

    builder.add_pointer_channel(clip, s_offset_lin, expected_pointers[0]);
    builder.add_pointer_channel(clip, s_offset_step, expected_pointers[1]);
    builder.add_pointer_channel(clip, s_rot, expected_pointers[2]);
    builder.add_pointer_channel(clip, s_scale, expected_pointers[3]);
    builder.add_pointer_channel(clip, s_color, expected_pointers[4]);
    builder.add_pointer_channel(clip, s_emissive, expected_pointers[5]);
    builder.add_channel(clip, s_slide, root, AnimationProperty.TRANSLATION);

    char[] glb = builder.to_glb(mem)!!;
    defer free(glb);

    // Inspect the actual GLB JSON chunk for extensionsUsed, pointer target layout,
    // forced material extensions, and absence of bufferView.target on animation data.
    @pool() {
        uint json_len = (uint)glb[12] | ((uint)glb[13] << 8) | ((uint)glb[14] << 16) | ((uint)glb[15] << 24);
        String glb_json = (String)glb[20 : json_len];
        Object* root_json = json::parse(tmem, glb_json)!!;
        defer root_json.free();

        Object* ext_used = root_json.get("extensionsUsed")!!;
        assert(json_array_count(ext_used, gltf::TEXTURE_TRANSFORM_EXTENSION) == 1);
        assert(json_array_count(ext_used, gltf::EMISSIVE_STRENGTH_EXTENSION) == 1);
        assert(json_array_count(ext_used, gltf::ANIMATION_POINTER_EXTENSION) == 1);

        Object* mat0 = root_json.get("materials")!!.get_at(0);
        Object* base_tt = mat0.get("pbrMetallicRoughness")!!.get("baseColorTexture")!!
            .get("extensions")!!.get(gltf::TEXTURE_TRANSFORM_EXTENSION)!!;
        assert(base_tt.get("offset")!!.len() == 2);
        assert(base_tt.get("scale")!!.len() == 2);
        assert(@ok(base_tt.get("rotation")), "emit_transform=true must emit rotation even when 0.0");
        assert(near((float)base_tt.get_float("rotation")!!, 0.0f));

        Object* em_tt = mat0.get("emissiveTexture")!!
            .get("extensions")!!.get(gltf::TEXTURE_TRANSFORM_EXTENSION)!!;
        assert(em_tt.get("offset")!!.len() == 2 && em_tt.get("scale")!!.len() == 2);
        assert(@ok(em_tt.get("rotation")));

        Object* em_str = mat0.get("extensions")!!.get(gltf::EMISSIVE_STRENGTH_EXTENSION)!!;
        assert(near((float)em_str.get_float("emissiveStrength")!!, 1.0f));

        Object* anim0_json = root_json.get("animations")!!.get_at(0);
        Object* ch_arr = anim0_json.get("channels")!!;
        assert(ch_arr.len() == 7);
        for (sz i = 0; i < 6; i++) {
            Object* ch = ch_arr.get_at(i);
            Object* tgt = ch.get("target")!!;
            assert(!@ok(tgt.get("node")), "KHR_animation_pointer target must NOT contain node");
            assert(tgt.get_string("path")!! == "pointer");
            String ptr = tgt.get("extensions")!!.get(gltf::ANIMATION_POINTER_EXTENSION)!!.get_string("pointer")!!;
            assert(ptr == expected_pointers[i]);
        }
        Object* node_tgt = ch_arr.get_at(6).get("target")!!;
        assert(node_tgt.get_int("node")!! == (int)root);
        assert(node_tgt.get_string("path")!! == "translation");

        Object* views_json = root_json.get("bufferViews")!!;
        Object* accessors_json = root_json.get("accessors")!!;
        uint[8] anim_accessors = {
            t_acc, offset_lin_acc, offset_step_acc, rot_acc, scale_acc, color_acc, emissive_acc, slide_acc
        };
        foreach (acc_idx : anim_accessors) {
            int bv_idx = accessors_json.get_at(acc_idx).get_int("bufferView")!!;
            assert(!@ok(views_json.get_at(bv_idx).get("target")),
                "animation key bufferView must not set target");
        }
    };

    // Reload the .glb from memory and verify parsed animation channels, pointers,
    // sampler metadata, bounds, and decoded binary key values.
    GltfStream stream = gltf::open_bytes(glb)!!;
    defer stream.close();
    stream.load_all_buffers()!!;

    assert(stream.gltf.animations.len() == 1);
    Animation clip_back = stream.gltf.animations[0];
    assert(clip_back.name == "VfxPointerClip");
    assert(near(clip_back.min_time, 0.0f) && near(clip_back.max_time, 1.5f));
    assert(clip_back.samplers.len() == 7);
    assert(clip_back.channels.len() == 7);

    for (sz i = 0; i < 6; i++) {
        assert(clip_back.channels[i].target.path == AnimationProperty.POINTER);
        assert(clip_back.channels[i].target.pointer == expected_pointers[i]);
    }
    assert(clip_back.channels[6].target.path == AnimationProperty.TRANSLATION);
    assert(clip_back.channels[6].target.node == root);

    assert(clip_back.samplers[0].interpolation == Interpolation.LINEAR);
    assert(clip_back.samplers[1].interpolation == Interpolation.STEP);
    assert(clip_back.samplers[2].interpolation == Interpolation.LINEAR);
    assert(clip_back.samplers[3].interpolation == Interpolation.LINEAR);
    assert(clip_back.samplers[4].interpolation == Interpolation.LINEAR);
    assert(clip_back.samplers[5].interpolation == Interpolation.LINEAR);

    // Check decoded VEC2 offset (LINEAR) keys & bounds.
    Accessor acc_off_lin = stream.gltf.accessors[clip_back.samplers[0].output];
    assert(acc_off_lin.type == AccessorType.VEC2 && acc_off_lin.data_type == DataType.FLOAT && acc_off_lin.count == 3);
    assert(near(acc_off_lin.min[0], 0.0f) && near(acc_off_lin.min[1], -0.25f));
    assert(near(acc_off_lin.max[0], 1.0f) && near(acc_off_lin.max[1], 0.5f));
    for (uint i = 0; i < 3; i++) {
        Vec2 v = stream.@cast_buffer(acc_off_lin, i, Vec2);
        assert(near(v.x, offset_lin_keys[i].x) && near(v.y, offset_lin_keys[i].y));
    }

    // Check decoded VEC2 offset (STEP) keys & bounds.
    Accessor acc_off_step = stream.gltf.accessors[clip_back.samplers[1].output];
    assert(acc_off_step.type == AccessorType.VEC2 && acc_off_step.count == 3);
    assert(near(acc_off_step.min[0], 0.0f) && near(acc_off_step.min[1], 0.0f));
    assert(near(acc_off_step.max[0], 0.5f) && near(acc_off_step.max[1], 0.75f));
    for (uint i = 0; i < 3; i++) {
        Vec2 v = stream.@cast_buffer(acc_off_step, i, Vec2);
        assert(near(v.x, offset_step_keys[i].x) && near(v.y, offset_step_keys[i].y));
    }

    // Check decoded SCALAR rotation keys & bounds.
    Accessor acc_rot = stream.gltf.accessors[clip_back.samplers[2].output];
    assert(acc_rot.type == AccessorType.SCALAR && acc_rot.data_type == DataType.FLOAT && acc_rot.count == 3);
    assert(near(acc_rot.min[0], 0.0f) && near(acc_rot.max[0], 3.1415927f));
    for (uint i = 0; i < 3; i++) {
        assert(near(stream.@cast_buffer(acc_rot, i, float), rot_keys[i]));
    }

    // Check decoded VEC2 scale keys & bounds.
    Accessor acc_scale = stream.gltf.accessors[clip_back.samplers[3].output];
    assert(acc_scale.type == AccessorType.VEC2 && acc_scale.count == 3);
    assert(near(acc_scale.min[0], 1.0f) && near(acc_scale.min[1], 0.5f));
    assert(near(acc_scale.max[0], 2.0f) && near(acc_scale.max[1], 1.0f));
    for (uint i = 0; i < 3; i++) {
        Vec2 v = stream.@cast_buffer(acc_scale, i, Vec2);
        assert(near(v.x, scale_keys[i].x) && near(v.y, scale_keys[i].y));
    }

    // Check decoded VEC4 baseColorFactor keys & bounds.
    Accessor acc_color = stream.gltf.accessors[clip_back.samplers[4].output];
    assert(acc_color.type == AccessorType.VEC4 && acc_color.data_type == DataType.FLOAT && acc_color.count == 3);
    assert(near(acc_color.min[0], 0.0f) && near(acc_color.min[1], 0.0f)
        && near(acc_color.min[2], 0.0f) && near(acc_color.min[3], 0.0f));
    assert(near(acc_color.max[0], 1.0f) && near(acc_color.max[1], 1.0f)
        && near(acc_color.max[2], 1.0f) && near(acc_color.max[3], 1.0f));
    for (uint i = 0; i < 3; i++) {
        Vec4 v = stream.@cast_buffer(acc_color, i, Vec4);
        assert(near(v.x, color_keys[i].x) && near(v.y, color_keys[i].y)
            && near(v.z, color_keys[i].z) && near(v.w, color_keys[i].w));
    }

    // Check decoded SCALAR emissiveStrength keys & bounds.
    Accessor acc_em = stream.gltf.accessors[clip_back.samplers[5].output];
    assert(acc_em.type == AccessorType.SCALAR && acc_em.data_type == DataType.FLOAT && acc_em.count == 3);
    assert(near(acc_em.min[0], 0.0f) && near(acc_em.max[0], 8.0f));
    for (uint i = 0; i < 3; i++) {
        assert(near(stream.@cast_buffer(acc_em, i, float), emissive_keys[i]));
    }

    // Verify forced material defaults round-trip cleanly.
    Material mat_back = stream.gltf.materials[0];
    assert(near(mat_back.emissiveStrength, 1.0f));
    assert(near(mat_back.baseColorTexture.offset.x, 0.0f) && near(mat_back.baseColorTexture.offset.y, 0.0f));
    assert(near(mat_back.baseColorTexture.scale.x, 1.0f) && near(mat_back.baseColorTexture.scale.y, 1.0f));
    assert(near(mat_back.baseColorTexture.rotation, 0.0f));
}

fn void test_animation_pointer_and_force_emit_edge_cases() {
    // WriteTextureRef defaults, is_transformed(), and same_as().
    WriteTextureRef plain = gltf::texture_ref(0);
    assert(!plain.emit_transform);
    assert(!plain.is_transformed());
    WriteTextureRef forced = gltf::texture_ref(0);
    forced.emit_transform = true;
    assert(forced.is_transformed());
    assert(!plain.same_as(forced));

    // A texture ref with texture == -1 and emit_transform = true must NOT declare KHR_texture_transform.
    {
        GltfBuilder b = gltf::builder();
        defer b.free();
        WriteTextureRef empty_ref = gltf::texture_ref(-1);
        empty_ref.emit_transform = true;
        b.add_material("empty_tex", base_color_texture: empty_ref);
        b.add_root(b.add_node("root"));
        assert(!b.any_texture_transform());
        DString json = b.to_json(mem);
        defer json.free();
        assert(!json.str_view().contains("KHR_texture_transform"));
        assert(!json.str_view().contains("KHR_animation_pointer"));
        assert(!json.str_view().contains("KHR_materials_emissive_strength"));
    }

    // Standard node animation without pointer channels must NOT declare KHR_animation_pointer.
    {
        GltfBuilder b = gltf::builder();
        defer b.free();
        uint node = b.add_node("mover");
        b.add_root(node);
        float[2] times = { 0.0f, 1.0f };
        Vec3[2] pos = { { 0, 0, 0 }, { 1, 0, 0 } };
        uint clip = b.add_animation("MoveOnly");
        uint samp = b.add_sampler(clip, b.add_times(times[..]), b.add_vectors(pos[..]));
        b.add_channel(clip, samp, node, AnimationProperty.TRANSLATION);
        assert(!b.any_animation_pointer());
        DString json = b.to_json(mem);
        defer json.free();
        assert(!json.str_view().contains("KHR_animation_pointer"));
    }

    // Empty slices for add_scalars / add_vec2_keys / add_vec4_keys and TrackingAllocator zero-leak check.
    TrackingAllocator tracker;
    tracker.init(mem);
    defer tracker.free();
    {
        GltfBuilder b = gltf::builder(&tracker);
        defer b.free();

        float[] empty_f = {};
        Vec2[] empty_v2 = {};
        Vec4[] empty_v4 = {};
        uint s0 = b.add_scalars(empty_f);
        uint s2 = b.add_vec2_keys(empty_v2);
        uint s4 = b.add_vec4_keys(empty_v4);
        assert(b.accessors[s0].count == 0 && b.accessors[s2].count == 0 && b.accessors[s4].count == 0);

        float[2] times = { 0.0f, 1.0f };
        float[2] vals = { -2.5f, 3.5f };
        uint clip = b.add_animation("LeakCheck");
        uint samp = b.add_sampler(clip, b.add_times(times[..]), b.add_scalars(vals[..]));
        b.add_pointer_channel(clip, samp, "/materials/0/extensions/KHR_materials_emissive_strength/emissiveStrength");
        b.add_material("m");
        b.add_root(b.add_node("root"));

        char[] glb = b.to_glb(&tracker)!!;
        defer alloc::free(&tracker, glb);
        assert(glb.len > 0);
    }
    assert(tracker.allocated() == 0, "GltfBuilder with pointer channels leaked %d bytes", tracker.allocated());
}
