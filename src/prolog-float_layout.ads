--  How a float is laid out once its shortest round-trip digits are known.
--  The digit search itself (Prolog.Writer.Float_Image) uses Text_IO.
--
--  SPARK: proved free of run-time errors, and proved to always produce
--  text with a '.' between two digits, so the result reads back as a float
--  and never as an integer.
package Prolog.Float_Layout with Pure, SPARK_Mode is

   subtype Digit is Character range '0' .. '9';

   Max_Digits : constant := 40;
   subtype Exponent is Integer range -400 .. 400;

   function Is_Digits (S : String) return Boolean is
     (S'Length in 1 .. Max_Digits
      and then (for all C of S => C in Digit));

   function Has_Float_Dot (S : String) return Boolean is
     (for some I in S'Range =>
        S (I) = '.' and then I > S'First and then I < S'Last
        and then S (I - 1) in Digit and then S (I + 1) in Digit);

   function Strip_Zeros (D : String) return String
     with Pre  => Is_Digits (D),
          Post => Is_Digits (Strip_Zeros'Result)
                  and then Strip_Zeros'Result'First = 1
                  and then Strip_Zeros'Result'Length <= D'Length
                  and then (Strip_Zeros'Result'Length = 1
                            or else Strip_Zeros'Result
                                      (Strip_Zeros'Result'Last) /= '0');
   --  D without trailing zeros, keeping at least one digit.

   function Layout (Negative : Boolean; D : String; Exp : Exponent)
     return String
     with Pre  => Is_Digits (D),
          Post => Has_Float_Dot (Layout'Result)
                  and then Layout'Result'First = 1
                  and then Layout'Result'Length <= 2 * Max_Digits + 20;
   --  The float whose decimal digits are D (D (D'First) before the point)
   --  times 10**Exp, as Scryer writes it: plain decimal notation when
   --  -5 <= Exp < 16 (0.00001, 1000000000000000.0), otherwise d.ddde<Exp>
   --  (1.0e-6, 1.0e16).

end Prolog.Float_Layout;
