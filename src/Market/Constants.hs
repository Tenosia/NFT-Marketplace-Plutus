{-# LANGUAGE NoImplicitPrelude #-}

-- | Market contract constants
-- This module defines all magic numbers and configuration values used throughout the contract
module Market.Constants
    ( marketFeePercent
    , marketFeePercentBulk
    , minAdaOutput
    , feeBasisPoints
    , royaltyBasisPoints
    ) where

import PlutusTx.Prelude as Plutus

-- | Standard marketplace fee: 2% (0.02)
-- Used for single NFT purchases
marketFeePercent :: Plutus.Rational
marketFeePercent = 2 % 100

-- | Bulk purchase marketplace fee: 1% (0.01)
-- Used for bulk purchases (buy' endpoint)
marketFeePercentBulk :: Plutus.Rational
marketFeePercentBulk = 1 % 100

-- | Minimum ADA required for UTXO outputs (1.7241 ADA = 1724100 lovelace)
-- This is the minimum amount required by Cardano protocol to prevent UTXO dust
minAdaOutput :: Plutus.Integer
minAdaOutput = 1724100

-- | Fee basis points: 10 = 1% (out of 1000 total basis points)
-- Used in on-chain validator for fee calculations
feeBasisPoints :: Plutus.Integer
feeBasisPoints = 10

-- | Royalty basis points divisor: 1000 = 100%
-- Used as the denominator for royalty percentage calculations
royaltyBasisPoints :: Plutus.Integer
royaltyBasisPoints = 1000

