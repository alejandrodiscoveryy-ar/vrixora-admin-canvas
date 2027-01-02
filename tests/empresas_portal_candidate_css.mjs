// Build actual application Tailwind CSS for the isolated visual fixture.
import {compile} from "@tailwindcss/node";
import {Scanner} from "@tailwindcss/oxide";
import {readFileSync,appendFileSync} from "node:fs";
import {resolve,dirname} from "node:path";
const src=resolve("src/styles.css");
const compiler=await compile(readFileSync(src,"utf8"),{base:dirname(src),onDependency(){}});
const scanner=new Scanner({sources:compiler.sources});
appendFileSync(process.argv[2],"\n"+compiler.build(scanner.scan()));
