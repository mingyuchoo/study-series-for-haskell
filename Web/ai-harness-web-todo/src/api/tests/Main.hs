module Main (
  main,
) where

import System.IO (hSetEncoding, stderr, stdout, utf8)
import Test.Hspec (hspec)
import Todo.Api.ContractSpec qualified
import Todo.Api.SecuritySpec qualified

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  hspec $ do
    Todo.Api.ContractSpec.spec
    Todo.Api.SecuritySpec.spec
