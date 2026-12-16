#!/usr/bin/env bash
# Independent descriptor checks. Run from the repository root with protoc
# and its standard includes installed. No compiler needed for cargo test.
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/input" "$work/expected"

cat > "$work/input/api.proto" <<'PROTO'
syntax="proto3";
package p;
import "bridge.proto";
import "google/protobuf/type.proto";
message M {
  E e=1;
  google.protobuf.Field.Kind kind=2;
  .google.protobuf.Field.Cardinality cardinality=3;
  string obsolete=4;
}
service Api { rpc Get(M) returns (M); }
PROTO
cat > "$work/input/bridge.proto" <<'PROTO'
syntax="proto3";
import public "types.proto";
PROTO
cat > "$work/input/types.proto" <<'PROTO'
syntax="proto3";
package p;
enum E { option allow_alias=true; ZERO=0; ONE=1; ALIAS=1; OLD=2; }
PROTO

# Compile the expected result independently. Include imports so that changes
# to the bridge and enum are visible in the descriptor comparison.
cp "$work/input/bridge.proto" "$work/expected/"
cat > "$work/expected/api.proto" <<'PROTO'
syntax = "proto3";
package p;
import "bridge.proto";
import "google/protobuf/type.proto";
message M {
  E e = 1;
  .google.protobuf.Field.Cardinality cardinality = 3;
  reserved 2, 4;
}
service Api { rpc Get(M) returns (M); }
PROTO
cat > "$work/expected/types.proto" <<'PROTO'
syntax = "proto3";
package p;
enum E { ZERO = 0; ONE = 1; reserved 2; }
PROTO
cat > "$work/trim.rules" <<'RULES'
+ p.Api
- p.M.obsolete
-! google.protobuf.Field.Kind
- p.E.ALIAS
- p.E.OLD
RULES

descriptor() {
  protoc -I "$work/$1" --include_imports --descriptor_set_out="$work/$2.pb" api.proto
}

descriptor input original
cargo run --quiet --locked --bin pbtrim -- fmt "$work/input/"*.proto
descriptor input formatted
cmp "$work/original.pb" "$work/formatted.pb"

cargo run --quiet --locked --bin pbtrim -- prune --root "$work/input" \
  --rules "$work/trim.rules" --out "$work/output"
descriptor expected expected
descriptor output pruned
cmp "$work/expected.pb" "$work/pruned.pb"
