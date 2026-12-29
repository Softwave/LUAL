# LUAL

**LUAL:** *The Lua Oriented Algorithmic Language.*
LUAL is a tiny programming language that compiles to Lua. 

It has a pleasant, C-like syntax. 

## Sample code 

```c
struct Player
{
    name;
    hp = 100;
    items = {};

    fn new(name) -> Player { .name = name; }
    fn take(item) -> self { .items[] = item; }
    fn hit(n) -> self { .hp -= n; }
}

fn Player->alive() -> .hp > 0;

let p = Player.new("Ann");
p->take("sword")->take("lamp")->hit(30);

for i, item in ipairs(p.items) {
    print("{i}: {item}");
}

let state = p->alive() ? "alive" : "dead";
print("{p.name} is {state} with {p.hp} hp");

// Floating point division 
print(10 / 3);

// Integer division 
print(10 ~/ 3);
```

## Run

You need Lua or LuaJIT. 

```sh
./lual file.lual			    # run program
./lual -c file.lual 		    # print lua output to stdout
./lual 						# interactive mode 
```

## Embedding

Put lual.lua in your project. 

```lua
local lual =  require("lual")

lual.install()
local game = require("game")
local f =  assert(lual.load("return 1 + 1"))
print(f())
```

`lual.compile(source, name)` returns the Lua output as a string or nil and an error.

## Language

See [learn.lual](/examples/learn.lual) to quickly learn the language. 

## Credits 

MIT © 2026 [Softwave](https://s0ftwave.net/). See [LICENSE](LICENSE).

Inspired by [Fennel](https://fennel-lang.org/) and [Erde](https://erde-lang.github.io/).
