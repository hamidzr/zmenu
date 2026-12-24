//! Case and diacritic folding for matching. Accented Latin letters map to their
//! ASCII base letters (case kept, the matchers handle ASCII case), so "cafe"
//! finds "Café". Greek and Cyrillic letters map to unaccented lowercase ones,
//! and combining marks are dropped, so decomposed text (macOS file names)
//! matches like composed text. Decomposed Korean and Japanese letters are
//! composed instead, as their parts tell words apart. Everything else passes through untouched. Labels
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

const Fold = struct {
    buf: [3]u8 = undefined,
    len: u8 = 0,
    consumed: usize,

    fn of(text: []const u8, consumed: usize) Fold {
        var f: Fold = .{ .len = @intCast(text.len), .consumed = consumed };
        @memcpy(f.buf[0..text.len], text);
        return f;
    }

    fn ofCodepoint(cp: u21, consumed: usize) Fold {
        var f: Fold = .{ .len = 3, .consumed = consumed };
        std.debug.assert((std.unicode.utf8Encode(cp, &f.buf) catch unreachable) == 3);
        return f;
    }

    fn slice(self: *const Fold) []const u8 {
        return self.buf[0..self.len];
    }
};

/// whether a code point starting with this byte can fold: U+00C0..U+053F,
/// U+1000..U+1FFF, U+3000..U+3FFF
fn isFoldLead(c: u8) bool {
    return (c >= 0xC3 and c <= 0xD4) or c == 0xE1 or c == 0xE3;
}

/// the three-byte code point at s[i], null for anything else
fn threeByteAt(s: []const u8, i: usize) ?u21 {
    if (i + 3 > s.len or s[i] & 0xF0 != 0xE0 or s[i + 1] & 0xC0 != 0x80 or s[i + 2] & 0xC0 != 0x80) return null;
    return (@as(u21, s[i] & 0x0F) << 12) | (@as(u21, s[i + 1] & 0x3F) << 6) | (s[i + 2] & 0x3F);
}

/// the syllable of a leading consonant, a vowel and an optional final consonant
/// (Unicode's Hangul composition)
fn composeHangul(s: []const u8, i: usize, lead: u21) ?Fold {
    if (lead < 0x1100 or lead > 0x1112) return null;
    const vowel = threeByteAt(s, i + 3) orelse return null;
    if (vowel < 0x1161 or vowel > 0x1175) return null;
    const syllable = 0xAC00 + ((lead - 0x1100) * 21 + (vowel - 0x1161)) * 28;
    const tail = threeByteAt(s, i + 6) orelse 0;
    if (tail < 0x11A8 or tail > 0x11C2) return .ofCodepoint(syllable, 6);
    return .ofCodepoint(syllable + (tail - 0x11A7), 9);
}

/// a kana followed by a separate voicing mark
fn composeKana(s: []const u8, i: usize) ?Fold {
    // U+3099 and U+309A, checked first as almost no text has them
    if (i + 6 > s.len or s[i + 3] != 0xE3 or s[i + 4] != 0x82) return null;
    const semi_voiced = switch (s[i + 5]) {
        0x99 => false,
        0x9A => true,
        else => return null,
    };
    const kana = threeByteAt(s, i) orelse return null;
    const composed = composedKana(kana, semi_voiced) orelse return null;
    return .ofCodepoint(composed, 6);
}

fn composedKana(kana: u21, semi_voiced: bool) ?u21 {
    // the four voiced katakana at the end of the block have no hiragana twin
    if (!semi_voiced and kana >= 0x30EF and kana <= 0x30F2) return kana + 8;
    // katakana sit 0x60 above the same hiragana
    const offset: u21 = if (kana >= 0x30A1) 0x60 else 0;
    const hiragana = kana - offset;
    if (semi_voiced) return switch (hiragana) {
        0x306F, 0x3072, 0x3075, 0x3078, 0x307B => kana + 2,
        else => null,
    };
    return switch (hiragana) {
        0x3046 => 0x3094 + offset,
        0x304B, 0x304D, 0x304F, 0x3051, 0x3053, 0x3055, 0x3057, 0x3059, 0x305B, 0x305D, 0x305F, 0x3061 => kana + 1,
        0x3064, 0x3066, 0x3068 => kana + 1,
        0x306F, 0x3072, 0x3075, 0x3078, 0x307B => kana + 1,
        0x309D => kana + 1,
        else => null,
    };
}

/// replacement for the sequence at s[i] (empty for a dropped mark), null when
/// it is left as is; never longer than the sequence
fn foldAt(s: []const u8, i: usize) ?Fold {
    if (!isFoldLead(s[i])) return null;
    if (s[i] == 0xE3) return composeKana(s, i);
    const consumed: usize = if (s[i] == 0xE1) 3 else 2;
    if (i + consumed > s.len) return null;
    var cp: u21 = s[i] & @as(u8, if (consumed == 3) 0x0F else 0x1F);
    for (s[i + 1 ..][0 .. consumed - 1]) |next| {
        if (next & 0xC0 != 0x80) return null;
        cp = (cp << 6) | (next & 0x3F);
    }
    if (isCombiningMark(cp)) return .of("", consumed);
    if (consumed == 3 and cp < 0x1E00) return composeHangul(s, i, cp);
    const text = foldedText(cp);
    if (text.len == 0) return null;
    return .of(text, consumed);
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
            len += f.len;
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
            @memcpy(out[n..][0..f.len], f.slice());
            n += f.len;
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
        const folded = foldAt(s, i);
        const text: []const u8 = if (folded) |*f| f.slice() else s[i..][0..1];
        const consumed: usize = if (folded) |f| f.consumed else 1;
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

test "decomposed Korean and Japanese fold to the composed letters" {
    var buf: [64]u8 = undefined;
    const cases = [_]struct { []const u8, []const u8 }{
        // with and without a final consonant, first and last syllable of the block
        .{ "\u{1112}\u{1161}\u{11AB}\u{1100}\u{1173}\u{11AF}.txt", "한글.txt" },
        .{ "\u{1109}\u{1161}\u{1100}\u{116A}", "사과" },
        .{ "\u{1100}\u{1161}\u{1112}\u{1175}\u{11C2}", "가힣" },
        .{ "\u{30AB}\u{3099}\u{30A4}\u{30C8}\u{3099}.pdf", "ガイド.pdf" },
        .{ "\u{306F}\u{309A}\u{3072}\u{3099}\u{3046}\u{3099}", "ぱびゔ" },
        .{ "\u{30DB}\u{309A}\u{30EF}\u{3099}\u{30F2}\u{3099}\u{30FD}\u{3099}", "ポヷヺヾ" },
    };
    for (cases) |case| try std.testing.expectEqualStrings(case[1], foldBuf(&buf, case[0]));
    // composed text, lone letter parts and marks that fit no letter stay as they are
    const same = [_][]const u8{ "한글", "ガイド", "カイト", "\u{1112}", "\u{1161}\u{11AB}", "\u{1112}x", "\u{3099}", "\u{30A2}\u{3099}", "\u{30AB}\u{309A}", "\u{30AB}\xE3\x82", "\u{1112}\xE1\x85" };
    for (same) |s| try std.testing.expectEqualStrings(s, foldBuf(&buf, s));
}
