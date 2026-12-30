import assert from "node:assert/strict";
import { supplyRoot, supplyPreview, type Milestone } from "../src/supply.ts";
import { readFileSync } from "node:fs";

const rows = JSON.parse(readFileSync(process.argv[2], "utf8")) as (Milestone & {root:string})[];
assert.equal(rows.length, 5);
for (const row of rows) {
  assert.equal(supplyRoot(row), row.root);
  for (const field of ["order", "use", "plan", "manifest"]) {
    assert.notEqual(supplyRoot({ ...row, [field]: "e".repeat(64) }), row.root);
    assert.throws(() => supplyRoot({ ...row, [field]: "" }));
  }
}
const terms = {price:"1760",value:"2400",alternative:"520",handling:"60",fees:"0",
  committed:"10",maximum:"1830",reserve:"20",cash:"1850"};
assert.deepEqual(supplyPreview(terms), {debit:"1820",exposure:"1830",benefit:"60",refused:[]});
assert.deepEqual(supplyPreview({...terms,fees:"60"}).refused,["outside-option","mandate","reserve"]);
for (const price of ["01", "1.1", "-1", " 8", (2n**256n).toString()]) assert.throws(() => supplyPreview({...terms,price}));
console.log("Five verified content commitments and buyer limit controls");
