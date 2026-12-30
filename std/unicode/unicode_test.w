// The tests of std/unicode: spot checks against the Unicode Character
// Database, and the ASCII paths against the tables.

test "categories" {
    assert(is_letter('a') && is_letter('Z') && is_letter('é') && is_letter('λ') && is_letter('世') && is_letter('ǅ'))
    assert(!is_letter('1') && !is_letter('_') && !is_letter(' ') && !is_letter('\u{2160}') && !is_letter('\u{10FFFF}'))
    assert(is_digit('7') && is_digit('\u{663}') && is_digit('\u{1D7CE}') && !is_digit('a') && !is_digit('\u{2160}'))
    assert(is_space(' ') && is_space('\t') && is_space('\r') && is_space('\u{85}') && is_space('\u{A0}'))
    assert(is_space('\u{2028}') && is_space('\u{3000}') && !is_space('\u{200B}') && !is_space('\u{180E}') && !is_space('x'))
    assert(is_id_start('x') && is_id_start('é') && !is_id_start('_') && !is_id_start('1') && !is_id_start('\u{300}'))
    assert(is_id_continue('_') && is_id_continue('1') && is_id_continue('\u{300}') && !is_id_continue('-') && !is_id_continue(' '))
    assert(VERSION == "15.1.0")
}

test "simple case mappings" {
    assert(to_lower('A') == 'a' && to_lower('a') == 'a' && to_lower('Σ') == 'σ' && to_lower('Ā') == 'ā' && to_lower('\u{130}') == 'i')
    assert(to_upper('a') == 'A' && to_upper('ς') == 'Σ' && to_upper('ā') == 'Ā' && to_upper('ß') == 'ß' && to_upper('ÿ') == 'Ÿ')
    assert(to_upper('\u{1F80}') == '\u{1F88}' && to_upper('\u{1F88}') == '\u{1F88}' && to_lower('\u{1F88}') == '\u{1F80}')
    assert(to_upper('ǆ') == 'Ǆ' && to_lower('Ǆ') == 'ǆ' && to_lower('ǅ') == 'ǆ' && to_upper('\u{10428}') == '\u{10400}')
    assert(to_lower('1') == '1' && to_upper('世') == '世')
}

test "the ASCII paths agree with the tables" {
    for c in 0..128 {
        r := cast(rune, c)
        p := props(r)
        assert(is_letter(r) == (p & LETTER != 0) && is_digit(r) == (p & DIGIT != 0))
        assert(is_space(r) == (p & SPACE != 0) && is_id_start(r) == (p & ID_START != 0))
        assert(is_id_continue(r) == (p & ID_CONTINUE != 0))
        assert(to_lower(r) == map_runs(false, r) && to_upper(r) == map_runs(true, r))
    }
}
