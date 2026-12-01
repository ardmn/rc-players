//! Structural text dumper for decoded `.rc` documents (`--dump`).

use std::fmt::Write;

use crate::model::*;

pub fn dump_document(doc: &RcDocument) -> String {
    let mut out = String::new();
    let h = &doc.header;
    let _ = writeln!(
        out,
        "Header v{}.{}.{} ({}) {}x{} density={} behavior={} ops={}",
        h.major,
        h.minor,
        h.patch,
        if h.modern { "modern" } else { "legacy" },
        h.width,
        h.height,
        h.density_at_generation,
        h.density_behavior,
        doc.operation_count
    );
    if !doc.named_variables.is_empty() {
        let _ = writeln!(out, "NamedVariables ({}):", doc.named_variables.len());
        for nv in &doc.named_variables {
            let _ = writeln!(out, "  #{} type={} {:?}", nv.id, nv.var_type, nv.name);
        }
    }
    if !doc.component_values.is_empty() {
        let _ = writeln!(out, "ComponentValues ({}):", doc.component_values.len());
        for cv in &doc.component_values {
            let _ = writeln!(
                out,
                "  comp={} type={} -> val_id={}",
                cv.component_id, cv.value_type, cv.value_id
            );
        }
    }
    if doc.has_3d {
        let _ = writeln!(
            out,
            "Extension3D: meshes={} draws={}",
            doc.three_d_mesh_count, doc.three_d_draw_count
        );
    }
    if !doc.unsupported_ops.is_empty() {
        let _ = writeln!(out, "UnsupportedOps ({}):", doc.unsupported_ops.len());
        for u in &doc.unsupported_ops {
            let _ = writeln!(
                out,
                "  @{} opcode={} ({}): {}",
                u.offset, u.opcode, u.name, u.note
            );
        }
    }
    let _ = writeln!(out, "Tree:");
    dump_node(&doc.root, doc, 1, &mut out);
    out
}

fn dump_node(node: &RcNode, doc: &RcDocument, depth: usize, out: &mut String) {
    let indent = "  ".repeat(depth);
    let label = match &node.kind {
        RcNodeKind::Root => "Root".to_string(),
        RcNodeKind::Content => "Content".to_string(),
        RcNodeKind::Box { h_pos, v_pos } => format!("Box(h={h_pos}, v={v_pos})"),
        RcNodeKind::Row {
            h_pos,
            v_pos,
            collapsible,
            ..
        } => format!(
            "{}(h={h_pos}, v={v_pos})",
            if *collapsible {
                "CollapsibleRow"
            } else {
                "Row"
            }
        ),
        RcNodeKind::Column {
            h_pos,
            v_pos,
            collapsible,
            ..
        } => format!(
            "{}(h={h_pos}, v={v_pos})",
            if *collapsible {
                "CollapsibleColumn"
            } else {
                "Column"
            }
        ),
        RcNodeKind::Flow { h_pos, v_pos, .. } => format!("Flow(h={h_pos}, v={v_pos})"),
        RcNodeKind::State { index_id, .. } => format!("State(index_id={index_id})"),
        RcNodeKind::FitBox { h_pos, v_pos } => format!("FitBox(h={h_pos}, v={v_pos})"),
        RcNodeKind::Canvas => "Canvas".to_string(),
        RcNodeKind::CanvasContent => "CanvasContent".to_string(),
        RcNodeKind::Text(props) => {
            let preview = doc
                .texts
                .get(&props.text_id)
                .map(|s| format!("{s:?}"))
                .unwrap_or_else(|| format!("#{}", props.text_id));
            format!(
                "Text({preview}, size={:?}, weight={:?}, style={}, color=0x{:08x}/{:?})",
                props.font_size.as_literal_f32(),
                props.font_weight.as_literal_f32(),
                props.font_style,
                props.color_argb,
                props.color_id
            )
        }
        RcNodeKind::Image {
            bitmap_id,
            scale_type,
            ..
        } => format!("Image(bitmap={bitmap_id}, scale={scale_type})"),
        RcNodeKind::Custom { config_id } => format!("Custom(config={config_id})"),
        RcNodeKind::RcDoc { url_id } => format!("RcDoc(url={url_id})"),
    };

    let _ = writeln!(
        out,
        "{indent}{label} [id={}, mods={}, draws={}]",
        node.component_id,
        node.modifiers.len(),
        node.draw_commands.len()
    );
    for m in &node.modifiers {
        let _ = writeln!(out, "{indent}  mod: {m:?}");
    }
    for cmd in &node.draw_commands {
        if let RcDrawCommand::ThreeD(c3) = cmd {
            let summary = match c3 {
                Rc3DCommand::DefineMesh {
                    id, indices, verts, ..
                } => format!(
                    "DefineMesh3D(id={id}, tris={}, verts={})",
                    indices.len() / 3,
                    verts.len() / 3
                ),
                Rc3DCommand::SetCamera { projection, .. } => {
                    format!("SetCamera3D(proj={projection})")
                }
                Rc3DCommand::MatrixOp { sub, args } => {
                    format!("Matrix3DOp(sub={sub}, args={})", args.len())
                }
                Rc3DCommand::DrawMesh { mesh_id, mode, .. } => {
                    format!("DrawMesh3D(mesh={mesh_id}, mode=0x{mode:x})")
                }
                Rc3DCommand::PaintState { sub, .. } => format!("Paint3DState(sub={sub})"),
                Rc3DCommand::SetLights { types, .. } => {
                    format!("SetLights3D(count={})", types.len())
                }
                Rc3DCommand::VectorExpression { id, dimension, .. } => {
                    format!("VectorExpression(id={id}, dim={dimension})")
                }
                Rc3DCommand::MeshExpression {
                    id, surface_type, ..
                } => {
                    format!("MeshExpression3D(id={id}, type={surface_type})")
                }
                Rc3DCommand::SetTexture { bitmap_id } => {
                    format!("SetTexture3D(bitmap={bitmap_id})")
                }
                Rc3DCommand::MeshPrimitive { id, prim_type, .. } => {
                    format!("MeshPrimitive3D(id={id}, type={prim_type})")
                }
            };
            let _ = writeln!(out, "{indent}  3d: {summary}");
        }
    }
    for child in &node.children {
        dump_node(child, doc, depth + 1, out);
    }
}
