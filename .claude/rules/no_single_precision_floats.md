# Floating point columns are double precision

**Every floating point column in MO's schema is double precision.**
Declare a new one as `t.column(:name, :double)`, not `t.float(:name)`,
which on MySQL means single precision.

A single-precision value does not survive the round trip to a client
and back into a query: MySQL hands over `0.58` where the column holds
`0.5799999833106995`, so a comparison seeded from a stored value
misses. `20261128120000_convert_float_columns_to_double.rb` carries the
measurements and the two bugs this caused.

`t.float(:name, limit: 53)` produces the same column, and the schema
dumper writes every double that way, so "double" does not appear in
`schema.rb` — a bare `t.float "name"` line is what to look for.

`test/style/no_single_precision_float_columns_test.rb` reads the loaded
schema and fails on any column left at single precision.
