module ParallelTest (tests) where

import Control.Exception (ErrorCall (ErrorCall), evaluate, try)
import Control.Monad (join)
import Fixture qualified
import Infrastructure.Parallel (Parallel)
import Infrastructure.Parallel qualified as Parallel
import Infrastructure.Scope qualified as Scope
import Protocol.JsonLine qualified as JsonLine
import Support qualified
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, assertFailure, testCase)

pool :: Parallel
pool = Parallel.create Parallel.offloadThreshold 4

tests :: [TestTree]
tests =
  [ testCase "map keeps order" $ do
      let items = [0 .. 9999 :: Int]
      assertEqual "values" (map (* 2) items) (Parallel.map pool (* 2) items)
  , testCase "small lists are mapped inline" $
      assertEqual "values" [2, 4 :: Int] (Parallel.map pool (* 2) [1, 2])
  , testCase "sequential has no workers" $ do
      assertEqual "sequential" 0 (Parallel.workerCount Parallel.sequential)
      assertEqual "no workers" Parallel.sequential (Parallel.create Parallel.offloadThreshold 0)
      assertEqual "pool" 4 (Parallel.workerCount pool)
  , testCase "decoding matches inline decoding" $ do
      let lines_ = map Fixture.line ["{'a':1}", "[1]", "not json", "{'b':'세계'}"]
      offloaded <- Scope.with $ \scope ->
        traverse (join . Parallel.decodeLater scope (Parallel.create 0 4)) lines_
      assertEqual "results" (map JsonLine.decode lines_) offloaded
      assertEqual
        "messages"
        (map (Support.errorMessage . JsonLine.decode) lines_)
        (map Support.errorMessage offloaded)
  , testCase "errors in jobs are re-raised" $ do
      let fragile item
            | item == (500 :: Int) = error "boom"
            | otherwise = item
      outcome <- try (evaluate (sum (Parallel.map pool fragile [0 .. 999])))
      case outcome of
        Left (ErrorCall message) -> assertEqual "failure" "boom" message
        Right total -> assertFailure ("expected a failure, got " <> show total)
  ]
