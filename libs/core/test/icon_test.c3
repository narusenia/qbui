module qbui::icon_test @test;
import qbui, std::collections::list, std::math;

const String RING = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 10">
  <path fill-rule="evenodd" d="M5 0a5 5 0 1 1 0 10A5 5 0 1 1 5 0zm0 2a3 3 0 1 0 0 6 3 3 0 1 0 0-6z"/>
  <path fill="none" stroke="currentColor" stroke-width="2" d="M12,5h6"/>
</svg>`;

fn void svg_paths_keep_their_view_box_fill_rule_and_stroke() {
	App app;
	app.init(mem);
	defer app.free();

	Icon icon = app.icon(RING)!!;
	IconData* data = app.icons[(sz)icon.id - 1];
	test::@check(data.view_box == (float[4]) { 0, 0, 20, 10 });
	test::eq(data.shapes.len(), 2);
	test::@check(data.shapes[0].filled && data.shapes[0].rule == EVEN_ODD && !data.shapes[0].stroked);
	test::@check(!data.shapes[1].filled && data.shapes[1].stroked && data.shapes[1].stroke_width == 2);

	@pool() {
		Polyline line;
		line.init(tmem);
		data.shapes[0].path.flatten(&line);
		test::eq(line.runs.len(), 2); // the ring and its hole
		foreach (p : line.run_points(line.runs[1])) {
			test::@check(math::abs((p - (float[<2>]) { 5, 5 }).length() - 3) < 0.05f, "hole point %s", p);
		}
		Polyline bar;
		bar.init(tmem);
		data.shapes[1].path.flatten(&bar);
		test::@check(bar.points[1] == (float[<2>]) { 18, 5 }); // `h6` is relative
	};
}

const String SHAPES = `<svg viewBox="0 0 24 24" fill="none">
  <g stroke="currentColor" stroke-width="3">
    <circle cx="12" cy="12" r="10"/>
    <line x1="2" y1="2" x2="22" y2="22"/>
  </g>
  <rect x="4" y="4" width="16" height="8" rx="2" fill="black"/>
  <ellipse cx="12" cy="12" rx="4" ry="2"/>
  <polyline points="1,1 5,1 5,5"/>
  <polygon points="0 0 4 0 4 4"/>
</svg>`;

fn void svg_shapes_and_groups_become_paths() {
	App app;
	app.init(mem);
	defer app.free();

	Icon icon = app.icon(SHAPES)!!;
	IconData* data = app.icons[(sz)icon.id - 1];
	test::eq(data.shapes.len(), 6);
	test::@check(data.shapes[0].stroked && data.shapes[0].stroke_width == 3 && !data.shapes[0].filled);
	test::@check(data.shapes[1].stroked, "the group's stroke reaches its second child");
	test::@check(data.shapes[2].filled && !data.shapes[2].stroked, "the group ends at </g>");
	@pool() {
		Polyline line;
		line.init(tmem);
		data.shapes[0].path.flatten(&line);
		foreach (p : line.points) {
			test::@check(math::abs((p - (float[<2>]) { 12, 12 }).length() - 10) < 0.05f, "circle point %s", p);
		}
		Polyline rect;
		rect.init(tmem);
		data.shapes[2].path.flatten(&rect);
		foreach (p : rect.points) test::@check(p.x >= 4 && p.x <= 20 && p.y >= 4 && p.y <= 12, "rect point %s", p);
		Polyline poly;
		poly.init(tmem);
		data.shapes[4].path.flatten(&poly);
		test::@check(poly.points[0] == (float[<2>]) { 1, 1 } && poly.points[2] == (float[<2>]) { 5, 5 });
	};
}

fn void svg_without_paths_is_unreadable() {
	App app;
	app.init(mem);
	defer app.free();
	test::@check(@catch(app.icon("<svg viewBox=\"0 0 1 1\"></svg>")) == qbui::ICON_UNREADABLE);
}

enum Marks : (String svg) {
	DOT { `<svg viewBox="0 0 4 2"><path d="M0 0H4V2H0Z"/></svg>` },
}

struct Row {
	int unused;
}

fn void Row.render(&self, Cx* cx) {
	cx.@div({ .align = START }) {
		cx.icon(Marks.DOT, { .h = 10 });
		cx.icon(IconName.CHECK);
		cx.text("x", { .font_size = 12 });
		cx.icon(qbui::icon(IconName.CHECK)); // the same icon as a value, as item fields hold it
		cx.icon((Icon) { }); // no icon
	};
}

fn void icon_elements_take_their_size_from_the_style_or_the_text() {
	App app;
	app.init(mem);
	defer app.free();
	qbui::create{Row}(&app, { });
	app.frame();
	Element* root = app.root_tree();
	@pool() {
		qbui::layout(root, 200, 100, &app.fonts);
	};
	Element* dot = root.first_child;
	Element* check = dot.next;
	test::eq(dot.rect.w, 20); // the view box is twice as wide as high
	test::eq(dot.rect.h, 10);
	test::eq(check.rect.w, app.theme.font_size.md);
	test::eq(app.icons.len(), 2); // each enum value is read once
	Element* same = check.next.next;
	test::eq((void*)same.icon, (void*)check.icon);
	test::eq((void*)same.next.icon, null);
	app.frame();
	test::eq(app.icons.len(), 2);
}

fn void svg_without_a_usable_size_falls_back_to_24() {
	App app;
	app.init(mem);
	defer app.free();
	Icon icon = app.icon(`<svg width="0" height="-3"><path d="M0 0L10 10"/></svg>`)!!;
	test::@check(app.icons[(sz)icon.id - 1].view_box == (float[4]) { 0, 0, 24, 24 });
}

fn void every_lucide_icon_reads_into_shapes_inside_its_view_box() {
	App app;
	app.init(mem);
	defer app.free();

	foreach (name : Lucide::values) {
		IconData* data = app.icons[(sz)app.icon(name.svg)!!.id - 1];
		test::@check(data.view_box == (float[4]) { 0, 0, 24, 24 }, "%s", name);
		foreach (shape : data.shapes) {
			bool fills = name.svg.contains(`fill="currentColor"`); // such as the hole of TAG
			test::@check(shape.stroked && shape.stroke_width == 2 && (!shape.filled || fills), "%s", name);
			@pool() {
				Polyline line;
				line.init(tmem);
				shape.path.flatten(&line);
				test::@check(line.runs.len() > 0, "%s has an empty shape", name);
				foreach (run : line.runs) {
					foreach (p : line.run_points(run)) {
						test::@check(p.x >= -0.5f && p.x <= 24.5f && p.y >= -0.5f && p.y <= 24.5f, "%s at %s", name, p);
					}
				}
			};
		}
	}
}

const String DUOTONE_ICON = `<svg viewBox="0 0 24 24" fill="none">
  <rect x="4" y="4" width="16" height="16" fill="#4b80c4" fill-opacity="0.25"/>
  <path stroke="currentColor" stroke-width="1.65" d="M4 4H20V20H4Z"/>
  <circle cx="12" cy="12" r="3" fill="#5ca882"/>
</svg>`;

struct DuotoneView {
	Icon icon;
}

fn void DuotoneView.render(&self, Cx* cx) {
	cx.icon(self.icon, { .w = 24, .h = 24, .color = qbui::rgb(0xe0e0e4) });
}

fn void multicolor_svg_icons_emit_ordered_color_and_opacity_layers() {
	App app;
	app.init(mem);
	defer app.free();

	Icon ic = app.icon(DUOTONE_ICON)!!;
	IconData* data = app.icons[(sz)ic.id - 1];
	test::@check(data.multicolor);
	test::eq(data.layers.len(), 3);
	test::@check(
		!data.layers[0].paint.use_current && data.layers[0].paint.color.r == 0x4b
			&& data.layers[0].paint.color.g == 0x80
			&& data.layers[0].paint.color.b == 0xc4
	);
	test::@check(math::abs(data.layers[0].paint.opacity - 0.25f) < 0.01f);
	test::@check(data.layers[1].paint.use_current && math::abs(data.layers[1].paint.opacity - 1.0f) < 0.01f);
	test::@check(
		!data.layers[2].paint.use_current && data.layers[2].paint.color.r == 0x5c
			&& data.layers[2].paint.color.g == 0xa8
			&& data.layers[2].paint.color.b == 0x82
	);

	qbui::create{DuotoneView}(&app, { .icon = ic });
	app.frame();
	Element* root = app.root_tree();
	@pool() {
		qbui::layout(root, 40, 40, &app.fonts);
		List{Quad} quads;
		quads.tinit();
		qbui::draw_list(root, &quads, null, &app.fonts, 2);
		test::eq(quads.len(), 3);
		// Layer 0: #4b80c4 at ~25% alpha
		test::@check(math::abs(quads[0].background[3] - 0.25f) < 0.02f);
		// Layer 1: currentColor (#e0e0e4) at 100% alpha
		test::@check(math::abs(quads[1].background[0] - (float)0xe0 / 255.0f) < 0.02f);
		// Layer 2: #5ca882 at 100% alpha
		test::@check(math::abs(quads[2].background[1] - (float)0xa8 / 255.0f) < 0.02f);
	};
}
