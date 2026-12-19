--  Checked 64-bit integer arithmetic for is/2.
--
--  SPARK: proved free of run-time errors. Each operation reports OK = False
--  exactly when the true result does not fit in 64 bits, and otherwise
--  returns the true result. The contracts state this in 128-bit
--  arithmetic, where the true result of every operation here fits.
package Prolog.Int_Ops with Pure, SPARK_Mode is

   subtype I64 is Long_Long_Integer;
   subtype Wide is Long_Long_Long_Integer;

   function W (X : I64) return Wide is (Wide (X));

   function Fits (X : Wide) return Boolean is
     (X in W (I64'First) .. W (I64'Last));

   type Checked is record
      OK    : Boolean := False;
      Value : I64 := 0;
   end record;

   function Neg (A : I64) return Checked
     with Post => Neg'Result.OK = Fits (-W (A))
                  and then (if Neg'Result.OK then W (Neg'Result.Value) = -W (A));

   function Abs_Of (A : I64) return Checked
     with Post => Abs_Of'Result.OK = Fits (abs W (A))
                  and then (if Abs_Of'Result.OK
                            then W (Abs_Of'Result.Value) = abs W (A));

   function Add (A, B : I64) return Checked
     with Post => Add'Result.OK = Fits (W (A) + W (B))
                  and then (if Add'Result.OK
                            then W (Add'Result.Value) = W (A) + W (B));

   function Sub (A, B : I64) return Checked
     with Post => Sub'Result.OK = Fits (W (A) - W (B))
                  and then (if Sub'Result.OK
                            then W (Sub'Result.Value) = W (A) - W (B));

   function Mul (A, B : I64) return Checked
     with Post => Mul'Result.OK = Fits (W (A) * W (B))
                  and then (if Mul'Result.OK
                            then W (Mul'Result.Value) = W (A) * W (B));

   --  Division by zero is the caller's to report (zero_divisor), so the
   --  divisions require B /= 0.

   function Trunc_Div (A, B : I64) return Checked
     with Pre  => B /= 0,
          Post => Trunc_Div'Result.OK = Fits (W (A) / W (B))
                  and then (if Trunc_Div'Result.OK
                            then W (Trunc_Div'Result.Value) = W (A) / W (B));
   --  ISO //: rounds toward zero.

   function Floor_Div (A, B : I64) return Checked
     with Pre  => B /= 0,
          Post => Floor_Div'Result.OK = not (A = I64'First and B = -1)
                  and then (if Floor_Div'Result.OK
                            then W (A) = W (B) * W (Floor_Div'Result.Value)
                                         + W (A mod B));
   --  ISO div: rounds toward negative infinity, so that
   --  A = B * (A div B) + (A mod B).

   function Rem_Of (A, B : I64) return I64 is (A rem B)
     with Pre => B /= 0;
   function Mod_Of (A, B : I64) return I64 is (A mod B)
     with Pre => B /= 0;
   --  Never overflow (I64'First rem -1 = 0).

   subtype Shift_Count is Natural range 0 .. 62;
   subtype Power_Of_Two is I64 range 1 .. 2 ** 62;
   type Power_Table is array (Shift_Count) of Power_Of_Two;
   Pow2 : constant Power_Table :=
       (
        1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096,
        8192, 16384, 32768, 65536, 131072, 262144, 524288,
        1048576, 2097152, 4194304, 8388608, 16777216, 33554432,
        67108864, 134217728, 268435456, 536870912, 1073741824,
        2147483648, 4294967296, 8589934592, 17179869184,
        34359738368, 68719476736, 137438953472, 274877906944,
        549755813888, 1099511627776, 2199023255552, 4398046511104,
        8796093022208, 17592186044416, 35184372088832,
        70368744177664, 140737488355328, 281474976710656,
        562949953421312, 1125899906842624, 2251799813685248,
        4503599627370496, 9007199254740992, 18014398509481984,
        36028797018963968, 72057594037927936, 144115188075855872,
        288230376151711744, 576460752303423488,
        1152921504606846976, 2305843009213693952,
        4611686018427387904);
   --  Pow2 (N) = 2**N, written out so the provers need no exponentiation.

   function Shift_Left (A, N : I64) return Checked
     with Post => (if N in 0 .. 62
                   then Shift_Left'Result = Mul (A, Pow2 (Shift_Count (N)))
                   elsif N >= 63 and A = 0 then Shift_Left'Result = (True, 0)
                   elsif N >= 64 then not Shift_Left'Result.OK);
   --  A << N, that is A * 2**N; a negative N shifts right.

   function Shift_Right (A, N : I64) return Checked
     with Post => (if N in 0 .. 62
                   then Shift_Right'Result
                        = Floor_Div (A, Pow2 (Shift_Count (N)))
                   elsif N >= 63
                   then Shift_Right'Result = (True, (if A < 0 then -1 else 0)));
   --  A >> N, an arithmetic shift: floor (A / 2**N), always representable
   --  for N >= 0. A negative N shifts left.

   function Power (A, E : I64) return Checked
     with Pre  => E >= 0,
          Post => (if E = 0 then Power'Result.OK and Power'Result.Value = 1)
                  and then (if E = 1 then Power'Result.OK
                                         and Power'Result.Value = A);
   --  A ^ E for E >= 0, built from Mul, so an OK result is exact.

   function Gcd (A, B : I64) return Checked
     with Post => (if Gcd'Result.OK then Gcd'Result.Value >= 0)
                  and then (if A = 0 and B = 0
                            then Gcd'Result.OK and Gcd'Result.Value = 0);
   --  Not OK only for gcd (I64'First, 0) and gcd (I64'First, I64'First),
   --  whose result is 2**63.

end Prolog.Int_Ops;
