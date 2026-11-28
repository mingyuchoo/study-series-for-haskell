module Main (main) where

import Test.Hspec (hspec)
import qualified Todo.Api.ContractSpec
import qualified Todo.Api.SecuritySpec

main :: IO ()
main = hspec $ do
  Todo.Api.ContractSpec.spec
  Todo.Api.SecuritySpec.spec
