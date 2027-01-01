// Two [later] constructs in one function: only the first is reported.
f :: fn() {
    #unchecked { }
    @m.run()
}
