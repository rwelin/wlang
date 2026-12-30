gen :: fn(name: code) -> code { return #quote { pub $(name) :: fn() -> int { return 41 } } }
@gen(answer)
