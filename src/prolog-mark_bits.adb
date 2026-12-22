package body Prolog.Mark_Bits with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   procedure Set_Mark (M : in out Word_Array; Off : Natural; Was : out Boolean) is
      W : constant Word_Index := Off / 64;
      I : constant Natural := Off mod 64;
   begin
      Was := Bit (M (W), I);
      M (W) := M (W) or 2 ** I;
   end Set_Mark;

   procedure Build_Prefix (M : Word_Array; P : out Count_Array; Total : out Natural) is
      Sum : Natural := 0;
   begin
      P := (others => 0);
      for W in M'Range loop
         P (W) := Sum;
         for I in 0 .. 63 loop
            pragma Assert (Live (M, W * 64 + I + 1)
                           = Live (M, W * 64 + I)
                             + (if Bit (M (W), I) then 1 else 0));
            if Bit (M (W), I) then
               Sum := Sum + 1;
            end if;
            pragma Loop_Invariant (Sum = Live (M, W * 64 + I + 1));
         end loop;
         pragma Loop_Invariant
           (for all V in M'First .. W => P (V) = Live (M, V * 64));
         pragma Loop_Invariant (Sum = Live (M, (W + 1) * 64));
      end loop;
      Total := Sum;
   end Build_Prefix;

   function Live_Before (M : Word_Array; P : Count_Array; Off : Natural)
     return Natural
   is
      W : constant Word_Index := Off / 64;
      R : constant Natural := Off mod 64;
      C : Natural := P (W);
   begin
      for I in 0 .. R - 1 loop
         pragma Assert (Live (M, W * 64 + I + 1)
                        = Live (M, W * 64 + I)
                          + (if Bit (M (W), I) then 1 else 0));
         if Bit (M (W), I) then
            C := C + 1;
         end if;
         pragma Loop_Invariant (C = Live (M, W * 64 + I + 1));
      end loop;
      return C;
   end Live_Before;

   procedure Lemma_Order (M : Word_Array; A, B : Natural) is
   begin
      for K in A + 1 .. B loop
         pragma Loop_Invariant (Live (M, A) <= Live (M, K));
         pragma Loop_Invariant
           (if Marked (M, A) then Live (M, A) < Live (M, K));
      end loop;
   end Lemma_Order;

end Prolog.Mark_Bits;
