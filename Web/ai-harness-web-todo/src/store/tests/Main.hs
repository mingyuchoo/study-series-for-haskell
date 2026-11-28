module Main (main) where

import Test.Hspec (hspec)
import qualified Todo.Store.RegressionSpec
import qualified Todo.Store.SqliteSpec

main :: IO ()
main = hspec $ do
  Todo.Store.SqliteSpec.spec
  Todo.Store.RegressionSpec.spec
