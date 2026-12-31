// the quote of module m1 declares its own t
pub decl :: fn() -> code { return #quote { t := 1 } }
// t here is m1's t (the same context and mark as decl's)
pub use :: fn() -> code { return #quote { assert(t == 1) } }
