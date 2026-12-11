import Domain.IdentitySpec qualified
import Domain.MarketSpec qualified
import Domain.TradingSpec qualified

import Test.Hspec

main :: IO ()
main = hspec $ do
  Domain.MarketSpec.spec
  Domain.IdentitySpec.spec
  Domain.TradingSpec.spec
