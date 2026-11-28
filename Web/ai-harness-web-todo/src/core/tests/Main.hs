module Main (main) where

import Test.Hspec (hspec)
import qualified Todo.Core.FilterSpec
import qualified Todo.Core.StatusSpec
import qualified Todo.Core.UseCaseSpec
import qualified Todo.Core.ValidationSpec

main :: IO ()
main = hspec $ do
  Todo.Core.StatusSpec.spec
  Todo.Core.ValidationSpec.spec
  Todo.Core.FilterSpec.spec
  Todo.Core.UseCaseSpec.spec
