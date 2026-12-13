// Icons: a subset of SVG read into paths, rasterized into the glyph atlas at each size they are drawn at.
module qbui;
import std::collections::list, std::collections::map, std::io::file, std::math, text, qbui::logging;

// c3fmt off: c3fmt 0.3.4 does not know `excuse` and indents it
<* The file could not be read, or the SVG has no path qbui reads. *>
excuse ICON_UNREADABLE;
// c3fmt on

<*
 An icon to draw with `cx.icon`: one loaded into the App, or SVG text read the first time it is drawn, such as a value
 of an icon enum made into an Icon with `qbui::icon`. The zero value is no icon.
*>
struct Icon {
	uint id; // 1 + its place in App.icons; 0 = not loaded
	String svg; // read on first use and kept, by its address, until the App is freed: it must live as long
}

<* Whether the icon is the zero one, which draws nothing. *>
fn bool Icon.is_empty(self) => !self.id && !self.svg.len;

<*
 An Icon of `value`: a value of an icon enum (an enum whose values hold SVG text in a field named `svg`), or an Icon,
 returned as it is. For fields that take any icon: `.icon = qbui::icon(Lucide.FILE)`.
*>
macro Icon icon(value) {
	$if $Typeof(value)::typeid == Icon::typeid:
		return value;
	$else
		return { .svg = value.svg };
	$endif
}

<* Color and opacity of one icon fill or stroke. *>
struct IconPaint @private {
	bool use_current; // true = tinted by the element's style.color
	Color color; // explicit RGBA when !use_current
	float opacity; // 0.0..=1.0 effective alpha multiplier
}

fn bool icon_paint_eq(IconPaint a, IconPaint b) @private {
	if (a.use_current != b.use_current) return false;
	if (math::abs(a.opacity - b.opacity) > 0.002f) return false;
	if (!a.use_current) {
		return a.color.r == b.color.r && a.color.g == b.color.g && a.color.b == b.color.b && a.color.a == b.color.a;
	}
	return true;
}

<* One draw operation (a shape's fill or stroke) belonging to a paint layer. *>
struct IconOp @private {
	uint shape_idx;
	bool is_stroke;
}

<* A contiguous paint run of shapes sharing one color/opacity, rasterized into one atlas entry. *>
struct IconLayer @private {
	IconPaint paint;
	uint op_start;
	uint op_end;
}

<* One `<path>` of an icon, in the units of its view box. *>
struct IconShape @private {
	Path path;
	FillRule rule;
	bool filled;
	bool stroked;
	float stroke_width;
	IconPaint fill_paint;
	IconPaint stroke_paint;
	float group_opacity;
}

<* An icon's shapes and the part of their plane it shows. *>
struct IconData {
	uint id;
	float[4] view_box; // x, y, width, height
	bool multicolor; // true when any drawn fill/stroke uses an explicit color or opacity < 1
	List{IconShape} shapes;
	List{IconOp} ops;
	List{IconLayer} layers;
}

<*
 Icons qbui itself draws, 24 x 24, stroked 2 units wide with round ends: `cx.icon(IconName.CHECK)`. Drawn for qbui
 and under its licence.
*>
enum IconName : (String svg) {
	CHECK {
		`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M4 12.5 9.5 18 20 6.5"/></svg>`
	},
	CLOSE {
		`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M6 6 18 18M18 6 6 18"/></svg>`
	},
	PLUS {
		`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M12 5V19M5 12H19"/></svg>`
	},
	MINUS { `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M5 12H19"/></svg>` },
	CHEVRON_UP {
		`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M6 15 12 9 18 15"/></svg>`
	},
	CHEVRON_DOWN {
		`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M6 9 12 15 18 9"/></svg>`
	},
	CHEVRON_LEFT {
		`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M15 6 9 12 15 18"/></svg>`
	},
	CHEVRON_RIGHT {
		`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M9 6 15 12 9 18"/></svg>`
	},
}

<*
 Read an icon from SVG text: the `viewBox` of `<svg>` and every `<path>`, `<circle>`, `<ellipse>`, `<rect>`, `<line>`,
 `<polyline>` and `<polygon>`, with `fill` (`none`, `currentColor`, `#RGB`, `#RRGGBB`, `#RRGGBBAA`, `white`, `black`,
 `transparent`), `fill-rule`, `stroke`, `stroke-width`, `opacity`, `fill-opacity` and `stroke-opacity` on the shape,
 a `<g>` around it or the `<svg>`. Monochrome `currentColor` icons draw in one pass using the element's style color;
 icons with explicit hex colors or partial opacity render each color layer in SVG paint order while scaling fixed
 layers by the element's alpha. The icon lives until the App is freed.
*>
fn Icon? App.icon(&self, String svg) {
	IconData* data = parse_icon(self, svg);
	if (!data.shapes.len()) return ICON_UNREADABLE~;
	return { .id = data.id };
}

<* Read an icon from the SVG file at `path`; see `icon`. *>
fn Icon? App.load_icon(&self, String path) {
	@pool() {
		char[] bytes = file::load_temp(path) ?? ICON_UNREADABLE~!;
		return self.icon((String)bytes);
	};
}

<*
 An icon element: `cx.icon(IconName.CHECK, { .color = t.primary, .w = 16 })`. `icon` is an `Icon` (the zero one draws
 nothing), or a value of an enum
 whose values hold SVG text in a field named `svg`, read on first use: `enum AppIcon : (String svg) { LOGO {
 $embed("logo.svg") } }`. Without `w` and `h` it is a square the size of its text; with one, the other follows the
 view box. It draws in the style's `color`, else its ancestors' text color.
*>
macro void Cx.icon(&self, icon, Style style = { }, ...) {
	self.open(style, $$FILE, $$LINE);
	attach_all(self, ...$vaarg);
	self.parent.icon = icon_data(self.app, qbui::icon(icon));
	self.close();
}

// What `icon` draws: its loaded icon, or its SVG text read the first time; null for the zero Icon.
fn IconData* icon_data(App* self, Icon icon) @private {
	if (icon.id) return self.icons[(sz)icon.id - 1];
	if (!icon.svg.len) return null;
	ulong key = (ulong)(uptr)icon.svg.ptr;
	if (try data = self.icon_sets.get(key)) return data;
	IconData* data = parse_icon(self, icon.svg);
	if (!data.shapes.len()) logging::warn("an icon's svg has no path qbui reads; it draws nothing");
	self.icon_sets.set(key, data);
	return data;
}

<* Free every icon. *>
fn void free_icons(App* self) @private {
	foreach (data : self.icons) {
		foreach (&shape : data.shapes) shape.path.free();
		data.shapes.free();
		data.ops.free();
		data.layers.free();
		alloc::free(self.allocator, data);
	}
	self.icons.free();
	self.icon_sets.free();
}

fn IconData* parse_icon(App* self, String svg) @private {
	if (!self.icons.allocator) {
		self.icons.init(self.allocator);
		self.icon_sets.init(self.allocator);
	}
	IconData* data = alloc::new(self.allocator, IconData);
	data.shapes.init(self.allocator);
	data.ops.init(self.allocator);
	data.layers.init(self.allocator);
	self.icons.push(data);
	data.id = (uint)self.icons.len();

	String root = tag(svg, "svg") ?? "";
	data.view_box = view_box(root);
	IconShape[GROUP_DEPTH] groups;
	groups[0] = shape_style(
		root,
		{
			.filled = true,
			.stroke_width = 1,
			.fill_paint = { .use_current = true, .opacity = 1 },
			.stroke_paint = { .use_current = true, .opacity = 1 },
			.group_opacity = 1,
		}
	);
	sz depth = 1;
	sz at = 0;
	while (try start = svg[at..].index_of_char('<')) {
		at += start + 1;
		sz? end = svg[at..].index_of_char('>');
		if (catch end) break;
		String t = svg[at:end];
		at += end + 1;
		if (t.starts_with("/g")) {
			if (depth > 1) depth--;
			continue;
		}
		String name = t[:name_length(t)];
		if (name == "g") {
			// shortcut: groups past GROUP_DEPTH share the style of the deepest one, enough for icons
			if (!t.ends_with("/") && depth < GROUP_DEPTH) groups[depth++] = shape_style(t, groups[depth - 1]);
			continue;
		}
		IconShape shape = shape_style(t, groups[depth - 1]);
		shape.path.init(self.allocator);
		if (add_element(&shape.path, name, t)) {
			data.shapes.push(shape);
		} else {
			shape.path.free();
		}
	}
	build_icon_layers(data);
	return data;
}

fn void push_icon_op(IconData* data, IconPaint paint, uint shape_idx, bool is_stroke) @private {
	if (paint.opacity <= 0.001f) return;
	if (!paint.use_current || paint.opacity < 0.999f) data.multicolor = true;
	uint op_idx = (uint)data.ops.len();
	data.ops.push({ .shape_idx = shape_idx, .is_stroke = is_stroke });
	if (data.layers.len() > 0) {
		IconLayer* last = &data.layers[data.layers.len() - 1];
		if (icon_paint_eq(last.paint, paint)) {
			last.op_end = op_idx + 1;
			return;
		}
	}
	data.layers.push({ .paint = paint, .op_start = op_idx, .op_end = op_idx + 1 });
}

fn void build_icon_layers(IconData* data) @private {
	foreach (i, &shape : data.shapes) {
		if (shape.filled) {
			IconPaint p = shape.fill_paint;
			p.opacity = math::clamp(p.opacity * shape.group_opacity, 0.0f, 1.0f);
			push_icon_op(data, p, (uint)i, false);
		}
		if (shape.stroked && shape.stroke_width > 0) {
			IconPaint p = shape.stroke_paint;
			p.opacity = math::clamp(p.opacity * shape.group_opacity, 0.0f, 1.0f);
			push_icon_op(data, p, (uint)i, true);
		}
	}
}

const GROUP_DEPTH @private = 16;

// The length of the element name at the start of a tag's text.
fn sz name_length(String t) @private {
	sz n = 0;
	while (n < t.len && t[n] != ' ' && t[n] != '/' && t[n] != '\n' && t[n] != '\t' && t[n] != '\r') n++;
	return n;
}

// Attribute `name` of a tag as a number, 0 when it is missing.
fn float number(String t, String name) @private => (attr(t, name) ?? "").to_float() ?? 0;

// Add the shape of element `name` with tag text `t` to `path`; false when it is not a shape qbui reads or is empty.
fn bool add_element(Path* path, String name, String t) @private {
	switch (name) {
		case "path":
			parse_path_data(path, attr(t, "d") ?? "");
		case "circle":
			float r = number(t, "r");
			if (r > 0) add_ellipse(path, number(t, "cx"), number(t, "cy"), r, r);
		case "ellipse":
			float rx = number(t, "rx");
			float ry = number(t, "ry");
			if (rx > 0 && ry > 0) add_ellipse(path, number(t, "cx"), number(t, "cy"), rx, ry);
		case "rect":
			add_rect(path, t);
		case "line":
			path.move_to(number(t, "x1"), number(t, "y1"));
			path.line_to(number(t, "x2"), number(t, "y2"));
		case "polyline":
		case "polygon":
			Numbers n = { attr(t, "points") ?? "", 0 };
			float[2] v;
			for (bool first = true; read(&n, v[..]); first = false) {
				if (first) {
					path.move_to(v[0], v[1]);
				} else {
					path.line_to(v[0], v[1]);
				}
			}
			if (name == "polygon" && path.segments.len()) path.close();
		default:
			return false;
	}
	return path.segments.len() > 0;
}

fn void add_ellipse(Path* path, float cx, float cy, float rx, float ry) @private {
	path.move_to(cx + rx, cy);
	path.arc_to(rx, ry, 0, false, true, cx - rx, cy);
	path.arc_to(rx, ry, 0, false, true, cx + rx, cy);
	path.close();
}

// A `<rect>`, with corners rounded by `rx` and `ry` (either one gives both, as in SVG).
fn void add_rect(Path* path, String t) @private {
	float x = number(t, "x");
	float y = number(t, "y");
	float w = number(t, "width");
	float h = number(t, "height");
	if (w <= 0 || h <= 0) return;
	float rx = number(t, "rx");
	float ry = number(t, "ry");
	if (!rx) rx = ry;
	if (!ry) ry = rx;
	rx = math::min(rx, w / 2);
	ry = math::min(ry, h / 2);
	path.move_to(x + rx, y);
	path.line_to(x + w - rx, y);
	path.arc_to(rx, ry, 0, false, true, x + w, y + ry);
	path.line_to(x + w, y + h - ry);
	path.arc_to(rx, ry, 0, false, true, x + w - rx, y + h);
	path.line_to(x + rx, y + h);
	path.arc_to(rx, ry, 0, false, true, x, y + h - ry);
	path.line_to(x, y + ry);
	path.arc_to(rx, ry, 0, false, true, x + rx, y);
	path.close();
}

// The text of the first `<name ...>` tag in `s`, without the brackets.
fn String? tag(String s, String name) @private {
	sz at = 0;
	while (true) {
		sz start = at + s[at..].index_of(name)!;
		at = start + name.len;
		if (!start || s[start - 1] != '<') continue;
		start--; // at the '<'
		sz end = s[start..].index_of_char('>')!;
		return s[start + 1 + name.len:end - 1 - name.len];
	}
}

// The value of attribute `name` in the text of a tag.
fn String? attr(String tag_text, String name) @private {
	sz at = 0;
	while (try i = tag_text[at..].index_of(name)) {
		sz start = at + i;
		at = start + name.len;
		bool whole = (start == 0 || tag_text[start - 1] == ' ' || tag_text[start - 1] == '\n'
			|| tag_text[start - 1] == '\t')
			&& at < tag_text.len
			&& tag_text[at] == '=';
		if (!whole || at + 1 >= tag_text.len) continue;
		char quote = tag_text[at + 1];
		if (quote != '"' && quote != '\'') continue;
		sz end = tag_text[at + 2..].index_of_char(quote)!;
		return tag_text[at + 2:end];
	}
	return NOT_FOUND~;
}

fn float[4] view_box(String svg_tag) @private {
	if (try v = attr(svg_tag, "viewBox")) {
		Numbers n = { v, 0 };
		float[4] box;
		foreach (&b : box) *b = n.next() ?? 0;
		if (box[2] > 0 && box[3] > 0) return box;
	}
	float w = (attr(svg_tag, "width") ?? "").to_float() ?? 24;
	float h = (attr(svg_tag, "height") ?? "").to_float() ?? 24;
	return { 0, 0, w > 0 ? w : 24, h > 0 ? h : 24 }; // a zero or negative size has nothing to scale from
}

fn int hex_digit(char c) @private {
	if (c >= '0' && c <= '9') return (int)(c - '0');
	if (c >= 'a' && c <= 'f') return (int)(c - 'a' + 10);
	if (c >= 'A' && c <= 'F') return (int)(c - 'A' + 10);
	return -1;
}

fn bool parse_hex_color(String s, Color* out) @private {
	if (s.len < 4 || s[0] != '#') return false;
	String h = s[1..];
	if (h.len == 3 || h.len == 4) {
		int r = hex_digit(h[0]);
		int g = hex_digit(h[1]);
		int b = hex_digit(h[2]);
		int a = h.len == 4 ? hex_digit(h[3]) : 15;
		if (r < 0 || g < 0 || b < 0 || a < 0) return false;
		*out = { (char)(r * 17), (char)(g * 17), (char)(b * 17), (char)(a * 17) };
		return true;
	}
	if (h.len == 6 || h.len == 8) {
		int r0 = hex_digit(h[0]);
		int r1 = hex_digit(h[1]);
		int g0 = hex_digit(h[2]);
		int g1 = hex_digit(h[3]);
		int b0 = hex_digit(h[4]);
		int b1 = hex_digit(h[5]);
		int a0 = h.len == 8 ? hex_digit(h[6]) : 15;
		int a1 = h.len == 8 ? hex_digit(h[7]) : 15;
		if (r0 < 0 || r1 < 0 || g0 < 0 || g1 < 0 || b0 < 0 || b1 < 0 || a0 < 0 || a1 < 0) return false;
		*out = { (char)(r0 * 16 + r1), (char)(g0 * 16 + g1), (char)(b0 * 16 + b1), (char)(a0 * 16 + a1) };
		return true;
	}
	return false;
}

fn bool parse_svg_paint(String val, IconPaint* out) @private {
	if (val == "none") return false;
	if (val == "currentColor" || val == "currentcolor") {
		out.use_current = true;
		return true;
	}
	if (val == "transparent") {
		out.use_current = false;
		out.color = { 0, 0, 0, 0 };
		return true;
	}
	if (val == "white") {
		out.use_current = false;
		out.color = { 255, 255, 255, 255 };
		return true;
	}
	if (val == "black") {
		out.use_current = false;
		out.color = { 0, 0, 0, 255 };
		return true;
	}
	Color parsed;
	if (parse_hex_color(val, &parsed)) {
		out.use_current = false;
		out.color = parsed;
		return true;
	}
	// Unknown color keywords fall back to currentColor so monochrome SVGs stay visible.
	out.use_current = true;
	return true;
}

// `inherited` with what the attributes of `tag_text` change.
fn IconShape shape_style(String tag_text, IconShape inherited) @private {
	IconShape s = inherited;
	if (try fill = attr(tag_text, "fill")) s.filled = parse_svg_paint(fill, &s.fill_paint);
	if (try rule = attr(tag_text, "fill-rule")) s.rule = rule == "evenodd" ? EVEN_ODD : NONZERO;
	if (try stroke = attr(tag_text, "stroke")) s.stroked = parse_svg_paint(stroke, &s.stroke_paint);
	if (try width = attr(tag_text, "stroke-width")) s.stroke_width = width.to_float() ?? 1;
	if (try op = attr(tag_text, "opacity")) {
		s.group_opacity = math::clamp(s.group_opacity * (op.to_float() ?? 1.0f), 0.0f, 1.0f);
	}
	if (try fop = attr(tag_text, "fill-opacity")) {
		s.fill_paint.opacity = math::clamp(fop.to_float() ?? 1.0f, 0.0f, 1.0f);
	}
	if (try sop = attr(tag_text, "stroke-opacity")) {
		s.stroke_paint.opacity = math::clamp(sop.to_float() ?? 1.0f, 0.0f, 1.0f);
	}
	return s;
}

// Numbers and flags of SVG path data, read one at a time.
struct Numbers @private {
	String s;
	sz at;
}

fn void skip_separators(Numbers* n) @private {
	while (n.at < n.s.len
		&& (n.s[n.at] == ' ' || n.s[n.at] == ',' || n.s[n.at] == '\n' || n.s[n.at] == '\t'
			|| n.s[n.at] == '\r')) n.at++;
}

fn float? Numbers.next(&self) {
	skip_separators(self);
	sz start = self.at;
	if (self.at < self.s.len && (self.s[self.at] == '-' || self.s[self.at] == '+')) self.at++;
	bool dot = false;
	bool digits = false;
	while (self.at < self.s.len) {
		char c = self.s[self.at];
		if (c.is_digit()) {
			digits = true;
		} else if (c == '.' && !dot) {
			dot = true;
		} else if ((c == 'e' || c == 'E') && digits) {
			self.at++;
			if (self.at < self.s.len && (self.s[self.at] == '-' || self.s[self.at] == '+')) self.at++;
			while (self.at < self.s.len && self.s[self.at].is_digit()) self.at++;
			break;
		} else {
			break;
		}
		self.at++;
	}
	if (!digits) {
		self.at = start;
		return NOT_FOUND~;
	}
	return self.s[start:self.at - start].to_float();
}

// An arc flag: one character, 0 or 1, which may touch the next number.
fn bool? Numbers.flag(&self) {
	skip_separators(self);
	if (self.at >= self.s.len || (self.s[self.at] != '0' && self.s[self.at] != '1')) return NOT_FOUND~;
	return self.s[self.at++] == '1';
}

// The next command letter, if the data has one before its next number.
fn char? Numbers.command(&self) {
	skip_separators(self);
	if (self.at >= self.s.len) return NOT_FOUND~;
	char c = self.s[self.at];
	if (c.is_alpha()) {
		self.at++;
		return c;
	}
	return NOT_FOUND~;
}

// Read `out.len` numbers; false when there are fewer.
fn bool read(Numbers* n, float[] out) @private {
	foreach (&v : out) {
		float? x = n.next();
		if (catch x) return false;
		*v = x;
	}
	return true;
}

<* Add SVG path data `d` to `path`; it stops at the first thing it cannot read. *>
fn void parse_path_data(Path* path, String d) @private {
	Numbers n = { d, 0 };
	float[<2>] pen;
	float[<2>] start;
	float[<2>] control; // the last control point, for S and T
	char last = 0;
	char command = 0;
	while (true) {
		if (try c = n.command()) {
			command = c;
		} else if (!command || n.at >= d.len) {
			return;
		}
		bool relative = command >= 'a';
		float[<2>] base = relative ? pen : (float[<2>]) { 0, 0 };
		char upper = relative ? command - 32 : command;
		float[7] v;
		switch (upper) {
			case 'M':
				if (!read(&n, v[:2])) return;
				pen = start = base + (float[<2>]) { v[0], v[1] };
				path.move_to(pen.x, pen.y);
				command = relative ? 'l' : 'L'; // further pairs are lines
			case 'L':
				if (!read(&n, v[:2])) return;
				pen = base + (float[<2>]) { v[0], v[1] };
				path.line_to(pen.x, pen.y);
			case 'H':
				if (!read(&n, v[:1])) return;
				pen.x = relative ? pen.x + v[0] : v[0];
				path.line_to(pen.x, pen.y);
			case 'V':
				if (!read(&n, v[:1])) return;
				pen.y = relative ? pen.y + v[0] : v[0];
				path.line_to(pen.x, pen.y);
			case 'C':
				if (!read(&n, v[:6])) return;
				float[<2>] c1 = base + (float[<2>]) { v[0], v[1] };
				control = base + (float[<2>]) { v[2], v[3] };
				pen = base + (float[<2>]) { v[4], v[5] };
				path.curve_to(c1.x, c1.y, control.x, control.y, pen.x, pen.y);
			case 'S':
				if (!read(&n, v[:4])) return;
				float[<2>] c1 = last == 'C' || last == 'S' ? 2 * pen - control : pen;
				control = base + (float[<2>]) { v[0], v[1] };
				pen = base + (float[<2>]) { v[2], v[3] };
				path.curve_to(c1.x, c1.y, control.x, control.y, pen.x, pen.y);
			case 'Q':
				if (!read(&n, v[:4])) return;
				control = base + (float[<2>]) { v[0], v[1] };
				pen = base + (float[<2>]) { v[2], v[3] };
				path.quad_to(control.x, control.y, pen.x, pen.y);
			case 'T':
				if (!read(&n, v[:2])) return;
				control = last == 'Q' || last == 'T' ? 2 * pen - control : pen;
				pen = base + (float[<2>]) { v[0], v[1] };
				path.quad_to(control.x, control.y, pen.x, pen.y);
			case 'A':
				if (!read(&n, v[:3])) return;
				bool? large = n.flag();
				bool? sweep = n.flag();
				if (catch large) return;
				if (catch sweep) return;
				if (!read(&n, v[3:2])) return;
				pen = base + (float[<2>]) { v[3], v[4] };
				path.arc_to(v[0], v[1], v[2], large, sweep, pen.x, pen.y);
			case 'Z':
				path.close();
				pen = start;
				command = 0; // Z takes no numbers
			default:
				return;
		}
		last = upper;
	}
}

<* The icon's size for layout: `style`'s w and h, the missing one from the view box, else its text size square. *>
fn float[<2>] icon_size(Element* e, Fonts* fonts) @private {
	float[4] box = e.icon.view_box;
	float w = e.style.w;
	float h = e.style.h;
	if (!w && !h) {
		float size = e.text_size(default_size(fonts));
		return { size, size };
	}
	if (!w) w = h * box[2] / box[3];
	if (!h) h = w * box[3] / box[2];
	return { w, h };
}

<* Empty pixels around an icon's bitmap, so strokes that touch its edge are not cut and sampling never reads past it. *>
const int ICON_PAD = 1;

<* The quad(s) of an icon element, rasterizing each color layer at its physical size on first use. *>
fn void push_icon(Element* e, List{Quad}* out, Fonts* fonts, float scale, Clip clip) @private {
	int w = (int)math::round(e.rect.w * scale);
	int h = (int)math::round(e.rect.h * scale);
	if (w <= 0 || h <= 0 || w > 0xffff || h > 0xffff) return;
	Color base = e.text_color(default_color(fonts));
	float x = math::round(e.rect.x * scale) - ICON_PAD;
	float y = math::round(e.rect.y * scale) - ICON_PAD;

	if (!e.icon.multicolor) {
		ulong key = (ulong)1 << 63 | (ulong)e.icon.id << 32 | (ulong)w << 16 | (ulong)h;
		text::AtlasGlyph? g = fonts.atlas.find(key);
		if (catch g) {
			@pool() {
				g = fonts.atlas.put(key, rasterize_icon(e.icon, w, h, tmem));
			};
		}
		if (catch g) return;
		if (!g.width) return;

		push_clipped(
			out,
			{
				.bounds = { x / scale, y / scale, g.width / scale, g.height / scale },
				.background = to_float(base),
				.params = { 0, 0, 0, 1 },
				.uv = { g.x, g.y, g.width, g.height },
			},
			clip
		);
		return;
	}

	float base_alpha = (float)base.a / 255.0f;
	foreach (li, &layer : e.icon.layers) {
		ulong layer_id = (((ulong)e.icon.id << 6) | ((ulong)li & 0x3f)) & 0x3fffffff;
		ulong key = ((ulong)3 << 62) | (layer_id << 32) | ((ulong)w << 16) | (ulong)h;
		text::AtlasGlyph? g = fonts.atlas.find(key);
		if (catch g) {
			@pool() {
				g = fonts.atlas.put(key, rasterize_icon_layer(e.icon, layer, w, h, tmem));
			};
		}
		if (catch g) continue;
		if (!g.width) continue;

		Color c = layer.paint.use_current ? base : layer.paint.color;
		float eff_a = layer.paint.use_current ? (float)base.a * layer.paint.opacity
			: (float)c.a * layer.paint.opacity * base_alpha;
		c.a = (char)math::clamp(math::round(eff_a), 0.0f, 255.0f);
		if (!c.a) continue;

		push_clipped(
			out,
			{
				.bounds = { x / scale, y / scale, g.width / scale, g.height / scale },
				.background = to_float(c),
				.params = { 0, 0, 0, 1 },
				.uv = { g.x, g.y, g.width, g.height },
			},
			clip
		);
	}
}

<* Rasterizes one color layer of a multicolor icon into a coverage bitmap. *>
fn text::Bitmap rasterize_icon_layer(IconData* icon, IconLayer* layer, int w, int h, Allocator allocator) @private {
	uint bw = (uint)(w + 2 * ICON_PAD);
	uint bh = (uint)(h + 2 * ICON_PAD);
	char[] pixels = alloc::new_array(allocator, char, (sz)bw * bh);
	float[4] box = icon.view_box;
	float k = math::min(w / box[2], h / box[3]);
	float[<2>] offset = {
		ICON_PAD + (w - box[2] * k) / 2 - box[0] * k,
		ICON_PAD + (h - box[3] * k) / 2 - box[1] * k,
	};

	@pool() {
		char[] coverage = mem::temp_array(char, pixels.len);
		for (uint oi = layer.op_start; oi < layer.op_end; oi++) {
			IconOp op = icon.ops[oi];
			IconShape* shape = &icon.shapes[op.shape_idx];
			Polyline line;
			line.init(tmem);
			shape.path.flatten(&line, { k, k }, offset);
			if (!op.is_stroke) {
				add_coverage(&line, bw, bh, shape.rule, coverage, pixels);
			} else if (shape.stroke_width > 0) {
				Polyline outline;
				outline.init(tmem);
				line.stroke_outline(&outline, shape.stroke_width * k);
				add_coverage(&outline, bw, bh, NONZERO, coverage, pixels);
			}
		}
	};
	return { .pixels = pixels, .width = bw, .height = bh };
}

<* The icon's coverage in `w` x `h` pixels with ICON_PAD around them, its view box fitted in and centered. *>
fn text::Bitmap rasterize_icon(IconData* icon, int w, int h, Allocator allocator) @private {
	uint bw = (uint)(w + 2 * ICON_PAD);
	uint bh = (uint)(h + 2 * ICON_PAD);
	char[] pixels = alloc::new_array(allocator, char, (sz)bw * bh);
	float[4] box = icon.view_box;
	float k = math::min(w / box[2], h / box[3]);
	float[<2>] offset = {
		ICON_PAD + (w - box[2] * k) / 2 - box[0] * k,
		ICON_PAD + (h - box[3] * k) / 2 - box[1] * k,
	};

	@pool() {
		char[] coverage = mem::temp_array(char, pixels.len);
		foreach (&shape : icon.shapes) {
			Polyline line;
			line.init(tmem);
			shape.path.flatten(&line, { k, k }, offset);
			if (shape.filled) {
				add_coverage(&line, bw, bh, shape.rule, coverage, pixels);
			}
			if (shape.stroked && shape.stroke_width > 0) {
				Polyline outline;
				outline.init(tmem);
				line.stroke_outline(&outline, shape.stroke_width * k);
				add_coverage(&outline, bw, bh, NONZERO, coverage, pixels);
			}
		}
	};
	return { .pixels = pixels, .width = bw, .height = bh };
}

// Rasterize `line` by `rule` and keep in `pixels` the larger coverage of the two.
fn void add_coverage(Polyline* line, uint w, uint h, FillRule rule, char[] scratch, char[] pixels) @private {
	text::Raster r;
	r.init(tmem, w, h);
	line.rasterize(&r);
	r.fill(scratch, rule == EVEN_ODD);
	foreach (i, c : scratch) if (c > pixels[i]) pixels[i] = c;
}
