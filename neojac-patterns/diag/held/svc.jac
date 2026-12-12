node Item {
    has i: int;
}

def:pub add(count: int) -> int {
    for i in range(count) {
        root.shared ++> Item(i=i);
    }
    return count;
}

def:pub total -> int {
    return len([root.shared --> [?:Item]]);
}

def:pub ping -> str {
    return "ok";
}
