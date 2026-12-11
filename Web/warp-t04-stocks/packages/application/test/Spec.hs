import Application.IdentityContextSpec qualified
import Application.MarketContextSpec qualified
import Application.MarketMachinesSpec qualified
import Application.TradingContextSpec qualified

import Test.Hspec

main :: IO ()
main = hspec $ do
  Application.MarketMachinesSpec.spec
  Application.MarketContextSpec.spec
  Application.IdentityContextSpec.spec
  Application.TradingContextSpec.spec
