// Copied into std/rt by rt_tags.out (E0427): a function used as a value
// needs the tag too, pub or not.
rt_taken :: fn() -> Error { return ok }
rt_uses :: fn() -> bool { return rt_taken != rt_taken }
