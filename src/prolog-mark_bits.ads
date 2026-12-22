--  The garbage collector's mark bitmap and the counts that turn a marked
--  cell's offset into its address after compaction (Prolog.Terms).
--
--  Offsets count cells above the collector's floor from 0. Live (M, Off)
--  is the number of marked offsets below Off, defined bit by bit; it is
--  ghost, a specification only. What is proved:
--
--  * Live_Before computes Live from the per-word prefix counts that
--    Build_Prefix fills in, so a cell's new offset is exactly the number of
--    survivors before it.
--  * Live (M, Off) <= Off: every survivor moves down or stays, so sliding
--    the survivors in order never overwrites one not yet copied.
--  * A marked offset has fewer survivors before it than any later offset
--    (Lemma_Order): two survivors never get the same new address, and their
--    order is kept, which is what keeps a choicepoint's saved heap top
--    meaningful after a collection.

package Prolog.Mark_Bits with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   type Word is mod 2**64;

   Max_Words : constant := 2**20;   --  2**26 cells, above Max_Heap
   subtype Word_Index is Natural range 0 .. Max_Words - 1;
   type Word_Array is array (Word_Index range <>) of Word;
   type Count_Array is array (Word_Index range <>) of Natural;

   function Bits (M : Word_Array) return Natural is (M'Length * 64);

   function Is_Bitmap (M : Word_Array) return Boolean is
     (M'First = 0 and then M'Length >= 1);

   function Bit (W : Word; I : Natural) return Boolean is
     ((W and 2 ** I) /= 0)
     with Pre => I < 64;

   function Marked (M : Word_Array; Off : Natural) return Boolean is
     (Bit (M (Off / 64), Off mod 64))
     with Pre => Is_Bitmap (M) and then Off < Bits (M);

   function Live (M : Word_Array; Off : Natural) return Natural is
     (if Off = 0 then 0
      else Live (M, Off - 1) + (if Marked (M, Off - 1) then 1 else 0))
     with Ghost,
          Pre => Is_Bitmap (M) and then Off <= Bits (M),
          Post => Live'Result <= Off,
          Subprogram_Variant => (Decreases => Off);

   procedure Set_Mark (M : in out Word_Array; Off : Natural; Was : out Boolean)
     with Pre  => Is_Bitmap (M) and then Off < Bits (M),
          Post => Marked (M, Off)
                  and then Was = Marked (M'Old, Off)
                  and then (for all K in 0 .. Bits (M) - 1 =>
                              (if K /= Off then Marked (M, K) = Marked (M'Old, K)));
   --  Was: it was already marked.

   function Is_Prefix (M : Word_Array; P : Count_Array) return Boolean is
     (P'First = 0 and then P'Last = M'Last
      and then (for all W in P'Range => P (W) = Live (M, W * 64)))
     with Ghost, Pre => Is_Bitmap (M);

   procedure Build_Prefix (M : Word_Array; P : out Count_Array; Total : out Natural)
     with Pre  => Is_Bitmap (M) and then P'First = 0 and then P'Last = M'Last,
          Post => Is_Prefix (M, P) and then Total = Live (M, Bits (M));

   function Live_Before (M : Word_Array; P : Count_Array; Off : Natural)
     return Natural
     with Pre  => Is_Bitmap (M) and then Off < Bits (M) and then Is_Prefix (M, P),
          Post => Live_Before'Result = Live (M, Off);

   procedure Lemma_Order (M : Word_Array; A, B : Natural)
     with Ghost,
          Pre  => Is_Bitmap (M) and then A < B and then B <= Bits (M),
          Post => Live (M, A) <= Live (M, B)
                  and then (if Marked (M, A) then Live (M, A) < Live (M, B));

end Prolog.Mark_Bits;
