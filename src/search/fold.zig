//! Case and diacritic folding for matching. Accented Latin letters map to their
//! ASCII base letters (case kept, the matchers handle ASCII case), so "cafe"
//! finds "Café". Greek and Cyrillic letters map to unaccented lowercase ones,
//! and combining marks are dropped, so decomposed text (macOS file names)
//! matches like composed text. Everything else passes through untouched. Labels
//! are folded once when items are set; the display text is never changed.

const std = @import("std");

const first_cp: u21 = 0xC0;
const last_cp: u21 = 0x17F;

// one char per code point starting at first_cp; '.' means no folding
const latin1 = "AAAAAA.CEEEEIIIIDNOOOOO.OUUUUY..aaaaaa.ceeeeiiiidnooooo.ouuuuy.y";
const ext_a = "AaAaAaCcCcCcCcDdDdEeEeEeEeEe" ++
    "GgGgGgGgHhHhIiIiIiIiIi..JjKkkLlLlLlLlLl" ++
    "NnNnNnnNnOoOoOo..RrRrRrSsSsSsSsTtTtTt" ++
    "UuUuUuUuUuUuWwYyYZzZzZzs";

const ligatures = [_]struct { cp: u21, text: []const u8 }{
    .{ .cp = 0xC6, .text = "AE" },
    .{ .cp = 0xE6, .text = "ae" },
    .{ .cp = 0xDF, .text = "ss" },
    .{ .cp = 0x132, .text = "IJ" },
    .{ .cp = 0x133, .text = "ij" },
    .{ .cp = 0x152, .text = "OE" },
    .{ .cp = 0x153, .text = "oe" },
    .{ .cp = 0x1E2, .text = "AE" },
    .{ .cp = 0x1E3, .text = "ae" },
    .{ .cp = 0x1FC, .text = "AE" },
    .{ .cp = 0x1FD, .text = "ae" },
    .{ .cp = 0x1FE, .text = "O" },
    .{ .cp = 0x1FF, .text = "o" },
    .{ .cp = 0x1E9E, .text = "SS" },
};

const table_len = last_cp - first_cp + 1;
const table: [table_len][]const u8 = blk: {
    const spec = latin1 ++ ext_a;
    std.debug.assert(spec.len == table_len);
    var t: [table_len][]const u8 = undefined;
    for (&t, 0..) |*slot, i| {
        slot.* = if (spec[i] == '.') "" else spec[i..][0..1];
    }
    for (ligatures) |lig| {
        if (lig.cp <= last_cp) t[lig.cp - first_cp] = lig.text;
    }
    break :blk t;
};

/// each letter followed by what it folds to; printed by scripts/fold_pairs.py
const pairs =
    "ƠOơoƯUưuǍAǎaǏIǐiǑOǒoǓUǔuǕUǖuǗUǘuǙUǚuǛUǜuǞAǟaǠAǡa" ++
    "ǦGǧgǨKǩkǪOǫoǬOǭoǰjǴGǵgǸNǹnǺAǻaȀAȁaȂAȃaȄEȅeȆEȇeȈI" ++
    "ȉiȊIȋiȌOȍoȎOȏoȐRȑrȒRȓrȔUȕuȖUȗuȘSșsȚTțtȞHȟhȦAȧaȨE" ++
    "ȩeȪOȫoȬOȭoȮOȯoȰOȱoȲYȳy" ++
    "ͰͱͲͳʹʹͶͷͿϳΆαΈεΉηΊιΌοΎυΏωΐιΑαΒβΓγΔδΕεΖζΗηΘθΙιΚκΛλ" ++
    "ΜμΝνΞξΟοΠπΡρΣσΤτΥυΦφΧχΨψΩωΪιΫυάαέεήηίιΰυςσϊιϋυόο" ++
    "ύυώωϏϗϓϒϔϒϘϙϚϛϜϝϞϟϠϡϢϣϤϥϦϧϨϩϪϫϬϭϮϯϴθϷϸϹϲϺϻϽͻϾͼϿͽ" ++
    "ЀеЁеЂђЃгЄєЅѕІіЇіЈјЉљЊњЋћЌкЍиЎуЏџАаБбВвГгДдЕеЖжЗз" ++
    "ИиЙиКкЛлМмНнОоПпРрСсТтУуФфХхЦцЧчШшЩщЪъЫыЬьЭэЮюЯя" ++
    "йиѐеёеѓгїіќкѝиўуѠѡѢѣѤѥѦѧѨѩѪѫѬѭѮѯѰѱѲѳѴѵѶѵѷѵѸѹѺѻѼѽ" ++
    "ѾѿҀҁҊҋҌҍҎҏҐґҒғҔҕҖҗҘҙҚқҜҝҞҟҠҡҢңҤҥҦҧҨҩҪҫҬҭҮүҰұҲҳҴҵ" ++
    "ҶҷҸҹҺһҼҽҾҿӀӏӁжӂжӃӄӅӆӇӈӉӊӋӌӍӎӐаӑаӒаӓаӔӕӖеӗеӘәӚәӛә" ++
    "ӜжӝжӞзӟзӠӡӢиӣиӤиӥиӦоӧоӨөӪөӫөӬэӭэӮуӯуӰуӱуӲуӳуӴчӵч" ++
    "ӶӷӸыӹыӺӻӼӽӾӿԀԁԂԃԄԅԆԇԈԉԊԋԌԍԎԏԐԑԒԓԔԕԖԗԘԙԚԛԜԝԞԟԠԡԢԣ" ++
    "ԤԥԦԧԨԩԪԫԬԭԮԯ" ++
    "ḀAḁaḂBḃbḄBḅbḆBḇbḈCḉcḊDḋdḌDḍdḎDḏdḐDḑdḒDḓdḔEḕeḖEḗe" ++
    "ḘEḙeḚEḛeḜEḝeḞFḟfḠGḡgḢHḣhḤHḥhḦHḧhḨHḩhḪHḫhḬIḭiḮIḯi" ++
    "ḰKḱkḲKḳkḴKḵkḶLḷlḸLḹlḺLḻlḼLḽlḾMḿmṀMṁmṂMṃmṄNṅnṆNṇn" ++
    "ṈNṉnṊNṋnṌOṍoṎOṏoṐOṑoṒOṓoṔPṕpṖPṗpṘRṙrṚRṛrṜRṝrṞRṟr" ++
    "ṠSṡsṢSṣsṤSṥsṦSṧsṨSṩsṪTṫtṬTṭtṮTṯtṰTṱtṲUṳuṴUṵuṶUṷu" ++
    "ṸUṹuṺUṻuṼVṽvṾVṿvẀWẁwẂWẃwẄWẅwẆWẇwẈWẉwẊXẋxẌXẍxẎYẏy" ++
    "ẐZẑzẒZẓzẔZẕzẖhẗtẘwẙyẠAạaẢAảaẤAấaẦAầaẨAẩaẪAẫaẬAậa" ++
    "ẮAắaẰAằaẲAẳaẴAẵaẶAặaẸEẹeẺEẻeẼEẽeẾEếeỀEềeỂEểeỄEễe" ++
    "ỆEệeỈIỉiỊIịiỌOọoỎOỏoỐOốoỒOồoỔOổoỖOỗoỘOộoỚOớoỜOờo" ++
    "ỞOởoỠOỡoỢOợoỤUụuỦUủuỨUứuỪUừuỬUửuỮUữuỰUựuỲYỳyỴYỵy" ++
    "ỶYỷyỸYỹy" ++
    "ἀαἁαἂαἃαἄαἅαἆαἇαἈαἉαἊαἋαἌαἍαἎαἏαἐεἑεἒεἓεἔεἕεἘεἙε" ++
    "ἚεἛεἜεἝεἠηἡηἢηἣηἤηἥηἦηἧηἨηἩηἪηἫηἬηἭηἮηἯηἰιἱιἲιἳι" ++
    "ἴιἵιἶιἷιἸιἹιἺιἻιἼιἽιἾιἿιὀοὁοὂοὃοὄοὅοὈοὉοὊοὋοὌοὍο" ++
    "ὐυὑυὒυὓυὔυὕυὖυὗυὙυὛυὝυὟυὠωὡωὢωὣωὤωὥωὦωὧωὨωὩωὪωὫω" ++
    "ὬωὭωὮωὯωὰαάαὲεέεὴηήηὶιίιὸοόοὺυύυὼωώωᾀαᾁαᾂαᾃαᾄαᾅα" ++
    "ᾆαᾇαᾈαᾉαᾊαᾋαᾌαᾍαᾎαᾏαᾐηᾑηᾒηᾓηᾔηᾕηᾖηᾗηᾘηᾙηᾚηᾛηᾜηᾝη" ++
    "ᾞηᾟηᾠωᾡωᾢωᾣωᾤωᾥωᾦωᾧωᾨωᾩωᾪωᾫωᾬωᾭωᾮωᾯωᾰαᾱαᾲαᾳαᾴαᾶα" ++
    "ᾷαᾸαᾹαᾺαΆαᾼαιιῂηῃηῄηῆηῇηῈεΈεῊηΉηῌηῐιῑιῒιΐιῖιῗιῘι" ++
    "ῙιῚιΊιῠυῡυῢυΰυῤρῥρῦυῧυῨυῩυῪυΎυῬρῲωῳωῴωῶωῷωῸοΌοῺω" ++
    "Ώωῼω";

/// a run of code points looked up in `pairs`
fn Block(comptime first: u21, comptime last: u21) type {
    return struct {
        const texts: [last - first + 1][]const u8 = blk: {
            @setEvalBranchQuota(200_000);
            var t: [last - first + 1][]const u8 = @splat("");
            var it = std.unicode.Utf8View.initComptime(pairs).iterator();
            while (it.nextCodepoint()) |cp| {
                const text = it.nextCodepointSlice().?;
                if (cp >= first and cp <= last) t[cp - first] = text;
            }
            for (ligatures) |lig| {
                if (lig.cp >= first and lig.cp <= last) t[lig.cp - first] = lig.text;
            }
            break :blk t;
        };
    };
}

fn foldedText(cp: u21) []const u8 {
    return switch (cp) {
        first_cp...last_cp => table[cp - first_cp],
        0x180...0x24F => Block(0x180, 0x24F).texts[cp - 0x180],
        0x370...0x52F => Block(0x370, 0x52F).texts[cp - 0x370],
        0x1E00...0x1FFF => Block(0x1E00, 0x1FFF).texts[cp - 0x1E00],
        else => "",
    };
}

fn isCombiningMark(cp: u21) bool {
    return cp >= 0x300 and cp <= 0x36F;
}

const Fold = struct { text: []const u8, consumed: usize };

/// whether a code point starting with this byte can fold: U+00C0..U+053F, U+1000..U+1FFF
fn isFoldLead(c: u8) bool {
    return (c >= 0xC3 and c <= 0xD4) or c == 0xE1;
}

/// replacement for the sequence at s[i] (empty for a dropped mark), null when
/// it is left as is; never longer than the sequence
fn foldAt(s: []const u8, i: usize) ?Fold {
    if (!isFoldLead(s[i])) return null;
    const consumed: usize = if (s[i] == 0xE1) 3 else 2;
    if (i + consumed > s.len) return null;
    var cp: u21 = s[i] & @as(u8, if (consumed == 3) 0x0F else 0x1F);
    for (s[i + 1 ..][0 .. consumed - 1]) |next| {
        if (next & 0xC0 != 0x80) return null;
        cp = (cp << 6) | (next & 0x3F);
    }
    if (isCombiningMark(cp)) return .{ .text = "", .consumed = consumed };
    const text = foldedText(cp);
    if (text.len == 0) return null;
    return .{ .text = text, .consumed = consumed };
}

fn changes(s: []const u8) bool {
    for (s, 0..) |c, i| {
        if (isFoldLead(c) and foldAt(s, i) != null) return true;
    }
    return false;
}

fn foldedLen(s: []const u8) usize {
    var len: usize = 0;
    var i: usize = 0;
    while (i < s.len) {
        if (foldAt(s, i)) |f| {
            len += f.text.len;
            i += f.consumed;
        } else {
            len += 1;
            i += 1;
        }
    }
    return len;
}

fn foldInto(out: []u8, s: []const u8) []u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < s.len) {
        if (foldAt(s, i)) |f| {
            @memcpy(out[n..][0..f.text.len], f.text);
            n += f.text.len;
            i += f.consumed;
        } else {
            out[n] = s[i];
            n += 1;
            i += 1;
        }
    }
    return out[0..n];
}

/// folded copy of s, or s itself (no allocation) when nothing folds
pub fn foldAlloc(allocator: std.mem.Allocator, s: []const u8) std.mem.Allocator.Error![]const u8 {
    if (!changes(s)) return s;
    const out = try allocator.alloc(u8, foldedLen(s));
    return foldInto(out, s);
}

/// fold into a caller buffer; returns s itself when nothing folds or buf is too small
pub fn foldBuf(buf: []u8, s: []const u8) []const u8 {
    if (!changes(s)) return s;
    if (foldedLen(s) > buf.len) return s;
    return foldInto(buf, s);
}

/// Folds `s` into `text_buf` and records, per folded byte, the byte range of the
/// original sequence it came from (`starts[i]..ends[i]`), so a match found in
/// folded text can be shown on the original label. A multi-byte letter folds to
/// one byte, a ligature to several bytes that all map to the same original
/// range, and a dropped mark belongs to the letter before it. Null when a buffer is too small.
pub fn foldWithMap(text_buf: []u8, starts: []u32, ends: []u32, s: []const u8) ?[]const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < s.len) {
        const text: []const u8, const consumed: usize = if (foldAt(s, i)) |f| .{ f.text, f.consumed } else .{ s[i..][0..1], 1 };
        if (n + text.len > text_buf.len or n + text.len > starts.len or n + text.len > ends.len) return null;
        for (text, 0..) |byte, offset| {
            text_buf[n + offset] = byte;
            starts[n + offset] = @intCast(i);
            ends[n + offset] = @intCast(i + consumed);
        }
        n += text.len;
        i += consumed;
        if (text.len == 0) extendLast(starts[0..n], ends[0..n], i);
    }
    return text_buf[0..n];
}

/// grows the range of the last original character to `end`
fn extendLast(starts: []const u32, ends: []u32, end: usize) void {
    var n = ends.len;
    while (n > 0 and starts[n - 1] == starts[ends.len - 1]) : (n -= 1) ends[n - 1] = @intCast(end);
}

test "foldWithMap maps folded bytes back to original ranges" {
    var text: [32]u8 = undefined;
    var starts: [32]u32 = undefined;
    var ends: [32]u32 = undefined;

    const cafe = foldWithMap(&text, &starts, &ends, "Café x").?;
    try std.testing.expectEqualStrings("Cafe x", cafe);
    try std.testing.expectEqual(@as(u32, 3), starts[3]);
    try std.testing.expectEqual(@as(u32, 5), ends[3]);
    // bytes after the two-byte letter shift by one
    try std.testing.expectEqual(@as(u32, 5), starts[4]);
    try std.testing.expectEqual(@as(u32, 6), ends[4]);

    const strasse = foldWithMap(&text, &starts, &ends, "Straße").?;
    try std.testing.expectEqualStrings("Strasse", strasse);
    try std.testing.expectEqual(@as(u32, 4), starts[4]);
    try std.testing.expectEqual(@as(u32, 6), ends[4]);
    try std.testing.expectEqual(@as(u32, 4), starts[5]);
    try std.testing.expectEqual(@as(u32, 6), ends[5]);
    try std.testing.expectEqual(@as(u32, 6), starts[6]);

    var tiny: [3]u8 = undefined;
    try std.testing.expect(foldWithMap(&tiny, &starts, &ends, "Café x") == null);
}

test "folds common Latin letters and keeps case" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("Cafe", foldBuf(&buf, "Café"));
    try std.testing.expectEqualStrings("Eclair", foldBuf(&buf, "Éclair"));
    try std.testing.expectEqualStrings("Uber", foldBuf(&buf, "Über"));
    try std.testing.expectEqualStrings("nino", foldBuf(&buf, "niño"));
    try std.testing.expectEqualStrings("Oslo Aland", foldBuf(&buf, "Øslo Åland"));
    try std.testing.expectEqualStrings("facade", foldBuf(&buf, "façade"));
    try std.testing.expectEqualStrings("Strasse", foldBuf(&buf, "Straße"));
    try std.testing.expectEqualStrings("Lodz Zolc", foldBuf(&buf, "Łódź Żółć"));
    try std.testing.expectEqualStrings("Cesky Sramek", foldBuf(&buf, "Český Šrámek"));
    try std.testing.expectEqualStrings("AEon oeuvre", foldBuf(&buf, "Æon œuvre"));
}

test "folds Greek, Cyrillic and more Latin the same composed or decomposed" {
    var buf: [64]u8 = undefined;
    const cases = [_]struct { []const u8, []const u8 }{
        .{ "H\u{E0} N\u{1ED9}i", "Ha Noi" },
        .{ "Ha\u{300} No\u{323}\u{302}i", "Ha Noi" },
        .{ "Bra\u{219}ov", "Brasov" },
        .{ "STRA\u{1E9E}E \u{1FD}on", "STRASSE aeon" },
        .{ "\u{419}\u{41E}\u{413}\u{401}", "\u{438}\u{43E}\u{433}\u{435}" },
        .{ "\u{438}\u{306}\u{43E}\u{433}\u{435}\u{308}", "\u{438}\u{43E}\u{433}\u{435}" },
        .{ "\u{39F}\u{394}\u{39F}\u{3A3}", "\u{3BF}\u{3B4}\u{3BF}\u{3C3}" },
        .{ "\u{3BF}\u{3B4}\u{3CC}\u{3C2}", "\u{3BF}\u{3B4}\u{3BF}\u{3C3}" },
    };
    for (cases) |case| try std.testing.expectEqualStrings(case[1], foldBuf(&buf, case[0]));
}

test "a dropped mark extends the range of its letter" {
    var text: [16]u8 = undefined;
    var starts: [16]u32 = undefined;
    var ends: [16]u32 = undefined;
    try std.testing.expectEqualStrings("Cafes", foldWithMap(&text, &starts, &ends, "Cafe\u{301}s").?);
    try std.testing.expectEqual(@as(u32, 3), starts[3]);
    try std.testing.expectEqual(@as(u32, 6), ends[3]);
    try std.testing.expectEqual(@as(u32, 6), starts[4]);
    // a mark with no letter before it is dropped without touching anything
    try std.testing.expectEqualStrings("a", foldWithMap(&text, &starts, &ends, "\u{301}a").?);
}

test "ASCII, other scripts and invalid UTF-8 pass through" {
    var buf: [64]u8 = undefined;
    const same = [_][]const u8{ "plain", "日本語", "ж", "x × y ÷ z", "\xE1", "\xE1\xBB", "\xE1\xBBA", "\xC3", "\xC3A", "ab\xC3" };
    for (same) |s| try std.testing.expectEqualStrings(s, foldBuf(&buf, s));
}

test "foldAlloc returns the input when nothing folds" {
    const allocator = std.testing.allocator;
    const plain = "no accents";
    const same = try foldAlloc(allocator, plain);
    try std.testing.expect(same.ptr == plain.ptr);

    const folded = try foldAlloc(allocator, "Zürich");
    defer allocator.free(folded);
    try std.testing.expectEqualStrings("Zurich", folded);
}

test "foldBuf falls back when the buffer is too small" {
    var buf: [2]u8 = undefined;
    try std.testing.expectEqualStrings("Café", foldBuf(&buf, "Café"));
}
