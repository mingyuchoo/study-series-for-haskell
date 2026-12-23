module Main (main) where

import ApplicationSpec qualified
import ContractSpec qualified
import InfrastructureSpec qualified
import PureSpec qualified
import Taskboard.Client (hideTeardownNoise)
import Test.Hspec
import TransportSpec qualified

main :: IO ()
main = hideTeardownNoise >> hspec specs

specs :: Spec
specs = do
    describe "순수 규칙" PureSpec.spec
    describe "프론트엔드와의 계약" ContractSpec.spec
    describe "유스케이스" ApplicationSpec.spec
    describe "인프라" InfrastructureSpec.spec
    describe "전송" TransportSpec.spec
