module Domain.Market.Random
  ( RngState (..)
  , mkRng
  , nextGauss
  , nextIntRange
  , nextLotSize
  , nextUniform
  ) where

import Data.Bits (shiftR, xor, (.|.))
import Data.Word (Word32)

newtype RngState = RngState Word32
  deriving stock (Eq, Show)

mkRng :: Word32 -> RngState
mkRng = RngState

nextUniform :: RngState -> (Double, RngState)
nextUniform (RngState s0) =
  let s1 = s0 + 0x6d2b79f5
      t0 = (s1 `xor` shiftR s1 15) * (s1 .|. 1)
      t1 = t0 `xor` (t0 + ((t0 `xor` shiftR t0 7) * (t0 .|. 61)))
      out = t1 `xor` shiftR t1 14
   in (fromIntegral out / 4294967296.0, RngState s1)

nextGauss :: RngState -> (Double, RngState)
nextGauss rng0 =
  let (u1Raw, rng1) = nextUniform rng0
      (u2, rng2) = nextUniform rng1
      u1 = max 1e-9 u1Raw
      z = sqrt ((-2.0) * log u1) * cos (2.0 * pi * u2)
   in (z, rng2)

nextLotSize :: RngState -> (Int, RngState)
nextLotSize rng0 =
  let (uRaw, rng1) = nextUniform rng0
      u = max 1e-9 uRaw
      lots = ceiling ((-log u) * 6.0) :: Int
   in (100 * max 1 lots, rng1)

nextIntRange :: Int -> Int -> RngState -> (Int, RngState)
nextIntRange lo hi rng0 =
  let (u, rng1) = nextUniform rng0
      spanSize = max 1 (hi - lo + 1)
      offset = min (spanSize - 1) (floor (u * fromIntegral spanSize))
   in (lo + offset, rng1)
