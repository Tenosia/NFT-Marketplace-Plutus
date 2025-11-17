{-# LANGUAGE DataKinds                  #-}
{-# LANGUAGE NoImplicitPrelude          #-}
{-# LANGUAGE OverloadedStrings          #-}
{-# LANGUAGE TemplateHaskell            #-}
{-# LANGUAGE TypeApplications           #-}
{-# LANGUAGE TypeFamilies               #-}
{-# LANGUAGE DerivingStrategies         #-}

-- | On-chain validator for the NFT marketplace
-- 
-- This module contains the Plutus validator that enforces the marketplace rules:
-- - Buy transactions must pay correct amounts (price, fees, royalties)
-- - Close transactions must be signed by the seller
-- - Only one NFT can be purchased per transaction
--
module Market.Onchain
    ( apiBuyScript
    , buyScriptAsShortBs
    , typedBuyValidator
    , Sale
    , buyValidator
    , buyValidatorHash
    , nftDatum
    ) where

import qualified Data.ByteString.Lazy  as LB
import qualified Data.ByteString.Short as SBS
import           Codec.Serialise       ( serialise )

import           Cardano.Api.Shelley (PlutusScript (..), PlutusScriptV1)
import qualified PlutusTx
import PlutusTx.Prelude as Plutus
    ( Bool(..), Eq((==)), (.), (||), length, (&&), Integer, Maybe(..), (>=), fromInteger, (*), ($), (%), (-), map )
import Ledger
    ( PubKeyHash(..),
      ValidatorHash,
      Address(Address),
      validatorHash,
      DatumHash,
      Datum(..),
      txOutDatum,
      txSignedBy,
      ScriptContext(scriptContextTxInfo),
      ownHash,
      TxInfo,
      Validator,
      TxOut,
      txInfoSignatories,
      unValidatorScript,
      txInInfoResolved,
      txInfoInputs,
      valuePaidTo,
      txOutAddress)
import qualified Ledger.Typed.Scripts      as Scripts
import qualified Plutus.V1.Ledger.Scripts as Plutus
import           Ledger.Value              as Value ( valueOf )
import qualified Plutus.V1.Ledger.Ada as Ada (fromValue, Ada (getLovelace))
import           Plutus.V1.Ledger.Credential (Credential(ScriptCredential))


import Market.Types    (NFTSale(..), SaleAction(..), MarketParams(..))
import Market.Constants (feeBasisPoints, royaltyBasisPoints)


-- | Extract NFT sale datum from a transaction output
-- Returns Nothing if the datum cannot be found or parsed
{-# INLINABLE nftDatum #-}
nftDatum :: TxOut -> (DatumHash -> Maybe Datum) -> Maybe NFTSale
nftDatum o f = do
    dh <- txOutDatum o
    Datum d <- f dh
    PlutusTx.fromBuiltinData d

-- | Main validator function
-- Validates both Buy and Close actions according to marketplace rules
{-# INLINABLE mkBuyValidator #-}
mkBuyValidator :: MarketParams -> NFTSale -> SaleAction -> ScriptContext -> Bool
mkBuyValidator mp nfts r ctx = case r of
    -- Buy action: verify payment amounts and NFT transfer
    Buy     -> checkFee (nPrice nfts) &&
               (valueOf (valuePaidTo info sig) (nCurrency nfts) (nToken nfts) == 1) &&
               checkSellerOut (nSeller nfts) (nRoyPrct nfts) (nPrice nfts) &&
               checkRoyalty (nRoyAddr nfts) (nRoyPrct nfts) (nPrice nfts) &&
               checkSingleBuy
    -- Close action: verify seller signature
    Close   -> txSignedBy (scriptContextTxInfo ctx) (nSeller nfts)

  where
    info :: TxInfo
    info = scriptContextTxInfo ctx

    sig :: PubKeyHash
    sig = case txInfoSignatories info of
            [pubKeyHash] -> pubKeyHash
            _            -> error "Expected exactly one signatory"

    -- | Ensure only one script input is consumed (prevents double-spending)
    checkSingleBuy :: Bool
    checkSingleBuy = let is = [ i | i <- map txInInfoResolved (txInfoInputs info), txOutAddress i == Address (ScriptCredential $ ownHash ctx) Nothing ] in
        length is == 1

    -- | Check that marketplace fee (1%) is paid
    checkFee :: Integer -> Bool
    checkFee price = fromInteger (Ada.getLovelace (Ada.fromValue (valuePaidTo info (feeAddr mp)))) >= feeBasisPoints % royaltyBasisPoints * fromInteger price

    -- | Check that seller receives correct amount after fees and royalties
    checkSellerOut :: PubKeyHash -> Integer -> Integer -> Bool
    checkSellerOut seller royPrct price = fromInteger (Ada.getLovelace (Ada.fromValue (valuePaidTo info seller))) >= (royaltyBasisPoints - feeBasisPoints - royPrct) % royaltyBasisPoints * fromInteger price

    -- | Check that royalty is paid if royalty percentage > 0
    checkRoyalty :: PubKeyHash -> Integer -> Integer -> Bool
    checkRoyalty royAddr royPrct price = (royPrct == 0) || (fromInteger (Ada.getLovelace (Ada.fromValue (valuePaidTo info royAddr))) >= royPrct % royaltyBasisPoints * fromInteger price)



data Sale
instance Scripts.ValidatorTypes Sale where
    type instance DatumType Sale    = NFTSale
    type instance RedeemerType Sale = SaleAction


typedBuyValidator :: MarketParams -> Scripts.TypedValidator Sale
typedBuyValidator mp = Scripts.mkTypedValidator @Sale
    ($$(PlutusTx.compile [|| mkBuyValidator ||]) `PlutusTx.applyCode` PlutusTx.liftCode mp)
    $$(PlutusTx.compile [|| wrap ||])
  where
    wrap = Scripts.wrapValidator @NFTSale @SaleAction


buyValidator :: MarketParams -> Validator
buyValidator = Scripts.validatorScript . typedBuyValidator

buyValidatorHash :: MarketParams -> ValidatorHash
buyValidatorHash = validatorHash . buyValidator

buyScript :: MarketParams -> Plutus.Script
buyScript = Ledger.unValidatorScript . buyValidator

buyScriptAsShortBs :: MarketParams -> SBS.ShortByteString
buyScriptAsShortBs = SBS.toShort . LB.toStrict . serialise . buyScript

apiBuyScript :: MarketParams -> PlutusScript PlutusScriptV1
apiBuyScript = PlutusScriptSerialised . buyScriptAsShortBs