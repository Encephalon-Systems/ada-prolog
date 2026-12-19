package body Prolog.Int_Ops with SPARK_Mode is

   function From (X : Wide) return Checked is
     (if Fits (X) then (OK => True, Value => I64 (X))
      else (OK => False, Value => 0))
     with Post => From'Result.OK = Fits (X)
                  and then (if From'Result.OK then W (From'Result.Value) = X);

   function Neg (A : I64) return Checked is (From (-W (A)));

   function Abs_Of (A : I64) return Checked is (From (abs W (A)));

   function Add (A, B : I64) return Checked is (From (W (A) + W (B)));

   function Sub (A, B : I64) return Checked is (From (W (A) - W (B)));

   function Mul (A, B : I64) return Checked is (From (W (A) * W (B)));

   function Trunc_Div (A, B : I64) return Checked is (From (W (A) / W (B)));

   function Floor_Div (A, B : I64) return Checked is
   begin
      if A = I64'First and B = -1 then
         return (OK => False, Value => 0);
      end if;
      declare
         R : constant I64 := A mod B;
         Q : constant Wide := (W (A) - W (R)) / W (B);
      begin
         --  A - R is an exact multiple of B, so the division is exact.
         pragma Assert ((W (A) - W (R)) mod W (B) = 0);
         pragma Assert (W (B) * Q = W (A) - W (R));
         pragma Assert (Fits (Q));
         return (OK => True, Value => I64 (Q));
      end;
   end Floor_Div;

   function Left (A : I64; N : Natural) return Checked
     with Post => (if N <= 62 then Left'Result = Mul (A, Pow2 (N))
                   elsif A = 0 then Left'Result = (True, 0)
                   elsif N >= 64 then not Left'Result.OK);

   function Left (A : I64; N : Natural) return Checked is
   begin
      if N <= 62 then
         return Mul (A, Pow2 (N));
      elsif A = 0 then
         return (OK => True, Value => 0);
      elsif N = 63 then
         --  Only -1 * 2**63 = I64'First fits.
         return (if A = -1 then (OK => True, Value => I64'First)
                 else (OK => False, Value => 0));
      else
         return (OK => False, Value => 0);
      end if;
   end Left;

   function Right (A : I64; N : Natural) return I64
     with Post => (if N <= 62 then Right'Result = Floor_Div (A, Pow2 (N)).Value
                   else Right'Result = (if A < 0 then -1 else 0));

   function Right (A : I64; N : Natural) return I64 is
   begin
      if N <= 62 then
         return Floor_Div (A, Pow2 (N)).Value;
      end if;
      --  |A| <= 2**63 <= 2**N, so the floor is 0 or -1.
      return (if A < 0 then -1 else 0);
   end Right;

   function Shift_Left (A, N : I64) return Checked is
   begin
      if N >= 0 then
         return Left (A, (if N > 64 then 64 else Natural (N)));
      elsif N >= -63 then
         return (OK => True, Value => Right (A, Natural (-N)));
      else
         return (OK => True, Value => (if A < 0 then -1 else 0));
      end if;
   end Shift_Left;

   function Shift_Right (A, N : I64) return Checked is
   begin
      if N >= 0 then
         return (OK => True,
                 Value => Right (A, (if N > 63 then 63 else Natural (N))));
      elsif N >= -64 then
         return Left (A, Natural (-N));
      else
         return (OK => A = 0, Value => 0);
      end if;
   end Shift_Right;

   function Power (A, E : I64) return Checked is
      Result : I64 := 1;
      Base   : I64 := A;
      Rest   : I64 := E;
      Step   : Checked;
   begin
      if E = 1 then
         return (OK => True, Value => A);
      end if;
      while Rest > 0 loop
         pragma Loop_Invariant (Rest in 1 .. E);
         pragma Loop_Variant (Decreases => Rest);
         if Rest mod 2 = 1 then
            Step := Mul (Result, Base);
            if not Step.OK then
               return (OK => False, Value => 0);
            end if;
            Result := Step.Value;
         end if;
         Rest := Rest / 2;
         if Rest > 0 then
            --  Base is used again, so an overflow here is a real one: the
            --  highest bit of E always multiplies Base into the result.
            --  (|A| <= 1 never overflows.)
            Step := Mul (Base, Base);
            if not Step.OK then
               return (OK => False, Value => 0);
            end if;
            Base := Step.Value;
         end if;
      end loop;
      return (OK => True, Value => Result);
   end Power;

   function Gcd (A, B : I64) return Checked is
      X : Wide := abs W (A);
      Y : Wide := abs W (B);
      T : Wide;
   begin
      while Y /= 0 loop
         pragma Loop_Invariant (X in 0 .. 2 ** 63 and Y in 1 .. 2 ** 63);
         pragma Loop_Variant (Decreases => Y);
         T := X mod Y;
         X := Y;
         Y := T;
      end loop;
      return From (X);
   end Gcd;

end Prolog.Int_Ops;
