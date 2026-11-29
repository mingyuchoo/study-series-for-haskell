module Main
  ( main
  ) where

import Test.Hspec (hspec)
import Todo.Api.ContractSpec qualified
import Todo.Api.SecuritySpec qualified

main :: IO ()
main = hspec $ do
  Todo.Api.ContractSpec.spec
  Todo.Api.SecuritySpec.spec
