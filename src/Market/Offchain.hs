{-# LANGUAGE NumericUnderscores         #-}
{-# LANGUAGE DataKinds                  #-}
{-# LANGUAGE OverloadedStrings          #-}
{-# LANGUAGE TypeApplications           #-}

module Market.Offchain
    ( endpoints
    )
    where

import qualified Data.Map                  as Map
import           Data.Monoid               as Mnd ( (<>), mconcat )
import           Control.Monad             ( void, forever )
import           Data.Aeson                (ToJSON)
import           Data.Text                 (Text)
import           Prelude                   (String, fromIntegral, ceiling, Float, (*), (-), (/), show, and, const, (<>))


import Plutus.Contract as Contract
    ( AsContractError,
      logError,
      logInfo,
      awaitTxConfirmed,
      endpoint,
      ownPubKeyHash,
      submitTxConstraintsWith,
      utxosAt,
      utxosTxOutTxAt,
      handleError,
      select,
      Contract,
      Promise(awaitPromise) )
import qualified PlutusTx
import PlutusTx.Prelude as Plutus
    ( return, Bool, Maybe(..), Eq((==)), (<$>), ($), Integer, (++), isJust, map )
import Ledger
    ( scriptAddress,
      pubKeyHash,
      getCardanoTxId,
      pubKeyHashAddress,
      CurrencySymbol,
      TokenName,
      ValidatorHash,
      Redeemer(Redeemer),
      Datum(Datum),
      TxOut(txOutValue),
      TxOutRef,
      ChainIndexTxOut, toTxOut )
import Ledger.Constraints as Constraints
    ( otherScript,
      typedValidatorLookups,
      unspentOutputs,
      mustPayToPubKey,
      mustPayToTheScript,
      mustSpendScriptOutput, mustPayToOtherScript )
import Ledger.Value as Value
    ( singleton,
      valueOf )
import qualified Plutus.V1.Ledger.Ada as Ada (lovelaceValueOf)
import Plutus.ChainIndex.Tx ( ChainIndexTx(_citxData) )

import           Market.Types               (MarketParams(..), NFTSale(..), SaleAction(..), SaleSchema, StartParams(..), BuyParams(..))
import           Market.Onchain             as O2 ( Sale, typedBuyValidator, buyValidator, buyValidatorHash, nftDatum )
import           Market.Constants           (marketFeePercent, marketFeePercentBulk, minAdaOutput)
import           Utility                    (wallet, walletPubKeyHash, mp)


startSale :: StartParams -> Contract w SaleSchema Text ()
startSale sp = do
    pkh <- Contract.ownPubKeyHash
    utxos <- utxosAt (pubKeyHashAddress pkh)
    let val     = Value.singleton (sCs sp) (sTn sp) 1
        nfts    = NFTSale { nSeller = pkh, nToken = sTn sp, nCurrency = sCs sp, nPrice = sPrice sp, nRoyAddr = walletPubKeyHash $ wallet 5, nRoyPrct = 0 }
        lookups = Constraints.unspentOutputs utxos <>
                  Constraints.typedValidatorLookups (O2.typedBuyValidator mp)
        tx      = Constraints.mustPayToTheScript nfts val
    ledgerTx <- submitTxConstraintsWith @O2.Sale lookups tx
    void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
    Contract.logInfo @String "startSale transaction confirmed"


-- | Calculate seller payment after fees and royalties
-- Takes price, royalty percentage (0-100), and fee percentage (as decimal, e.g., 0.02 for 2%)
calculateSellerPayment :: Integer -> Integer -> Float -> Integer
calculateSellerPayment price royPrct feePercent = 
    ceiling $ (1 - feePercent - fromIntegral royPrct / 100) * fromIntegral price

-- | Calculate marketplace fee
calculateMarketFee :: Integer -> Float -> Integer
calculateMarketFee price feePercent = ceiling $ feePercent * fromIntegral price

-- | Calculate royalty payment
calculateRoyalty :: Integer -> Integer -> Integer
calculateRoyalty price royPrct = ceiling $ fromIntegral royPrct / 100 * fromIntegral price

buy :: BuyParams -> Contract w SaleSchema Text ()
buy bp = do
    pkh <- Contract.ownPubKeyHash
    sale <- findSale (bCs bp, bTn bp)
    case sale of
        Nothing -> Contract.logError @String $ "No sale found for token: " <> show (bCs bp) <> "." <> show (bTn bp)
        Just (oref, o, nfts) -> do
            let r       = Redeemer $ PlutusTx.toBuiltinData Buy
                val     = Value.singleton (nCurrency nfts) (nToken nfts) 1
                valAdaS = Ada.lovelaceValueOf $ calculateSellerPayment (nPrice nfts) (nRoyPrct nfts) 0.02
                valAdaF = Ada.lovelaceValueOf $ calculateMarketFee (nPrice nfts) 0.02
            let lookups = Constraints.typedValidatorLookups (O2.typedBuyValidator mp) <>
                          Constraints.unspentOutputs (Map.singleton oref o)   <>
                          Constraints.otherScript (O2.buyValidator mp)
                tx      = Constraints.mustSpendScriptOutput oref r           <>
                          Constraints.mustPayToPubKey pkh val                <>
                          Constraints.mustPayToPubKey (nSeller nfts) valAdaS <>
                          Constraints.mustPayToPubKey (feeAddr mp) valAdaF
            if nRoyPrct nfts == 0 then do
                ledgerTx <- submitTxConstraintsWith lookups tx
                void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
                Contract.logInfo @String "buy transaction confirmed"
            else do
               let valRoy  = Ada.lovelaceValueOf $ calculateRoyalty (nPrice nfts) (nRoyPrct nfts)
                   txFinal = Constraints.mustPayToPubKey (nRoyAddr nfts) valRoy <> tx
               ledgerTx <- submitTxConstraintsWith lookups txFinal
               void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
               Contract.logInfo @String "buy transaction confirmed"


buy' :: (BuyParams, BuyParams) -> Contract w SaleSchema Text ()
buy' (bp1, bp2) = do
    pkh <- Contract.ownPubKeyHash
    sale1 <- findSale (bCs bp1, bTn bp1)
    case sale1 of
        Nothing -> Contract.logError @String $ "No sale found for first token: " <> show (bCs bp1) <> "." <> show (bTn bp1)
        Just (oref, o, nfts) -> do
            sale2 <- findSale (bCs bp2, bTn bp2)
            case sale2 of
                Nothing -> Contract.logError @String $ "No sale found for second token: " <> show (bCs bp2) <> "." <> show (bTn bp2)
                Just (oref', o', nfts') -> do
                    let r       = Redeemer $ PlutusTx.toBuiltinData Buy
                        val     = Value.singleton (nCurrency nfts) (nToken nfts) 1
                        val'    = Value.singleton (nCurrency nfts') (nToken nfts') 1
                        valAdaS = Ada.lovelaceValueOf $ calculateSellerPayment (nPrice nfts) (nRoyPrct nfts) 0.01
                        valAdaF = Ada.lovelaceValueOf $ calculateMarketFee (nPrice nfts) 0.01
                    let lookups = Constraints.typedValidatorLookups (O2.typedBuyValidator mp) <>
                                  Constraints.unspentOutputs (Map.singleton oref o)   <>
                                  Constraints.unspentOutputs (Map.singleton oref' o')   <>
                                  Constraints.otherScript (O2.buyValidator mp)
                        tx      = Constraints.mustSpendScriptOutput oref r           <>
                                  Constraints.mustSpendScriptOutput oref' r          <>
                                  Constraints.mustPayToPubKey pkh val                <>
                                  Constraints.mustPayToPubKey pkh val'               <>
                                  Constraints.mustPayToPubKey (nSeller nfts) valAdaS <>
                                  Constraints.mustPayToPubKey (feeAddr mp) valAdaF
                    if nRoyPrct nfts == 0 then do
                        ledgerTx <- submitTxConstraintsWith lookups tx
                        void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
                        Contract.logInfo @String "bulk buy transaction confirmed"
                    else do
                        let valRoy  = Ada.lovelaceValueOf $ calculateRoyalty (nPrice nfts) (nRoyPrct nfts)
                            txFinal = Constraints.mustPayToPubKey (nRoyAddr nfts) valRoy <> tx
                        ledgerTx <- submitTxConstraintsWith lookups txFinal
                        void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
                        Contract.logInfo @String "bulk buy transaction confirmed"


update :: (BuyParams, Integer) -> Contract w SaleSchema Text ()
update (bp, newprice) = do
    if newprice <= 0 then
        Contract.logError @String "Price must be greater than zero"
    else do
        sale <- findSale (bCs bp, bTn bp)
        case sale of
            Nothing -> Contract.logError @String $ "No sale found for token: " <> show (bCs bp) <> "." <> show (bTn bp)
            Just (oref, o, nfts) -> do
                let r       = Redeemer $ PlutusTx.toBuiltinData Close
                    val     = Value.singleton (nCurrency nfts) (nToken nfts) 1
                    nfts'   = nfts { nPrice = newprice }
                    lookups = Constraints.typedValidatorLookups (O2.typedBuyValidator mp) <>
                              Constraints.otherScript (O2.buyValidator mp)                <>
                              Constraints.unspentOutputs (Map.singleton oref o)
                    tx      = Constraints.mustSpendScriptOutput oref r <>
                              Constraints.mustPayToTheScript nfts' val
                ledgerTx <- submitTxConstraintsWith lookups tx
                void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
                Contract.logInfo @String $ "Price updated to " <> show newprice


close :: BuyParams -> Contract w SaleSchema Text ()
close bp = do
    sale <- findSale (bCs bp, bTn bp)
    case sale of
        Nothing -> Contract.logError @String $ "No sale found for token: " <> show (bCs bp) <> "." <> show (bTn bp)
        Just (oref, o, nfts) -> do
            let r       = Redeemer $ PlutusTx.toBuiltinData Close
                val     = Value.singleton (nCurrency nfts) (nToken nfts) 1 <> Ada.lovelaceValueOf minAdaOutput
                lookups = Constraints.typedValidatorLookups (O2.typedBuyValidator mp) <>
                          Constraints.otherScript (O2.buyValidator mp)                <>
                          Constraints.unspentOutputs (Map.singleton oref o)
                tx      = Constraints.mustSpendScriptOutput oref r      <>
                          Constraints.mustPayToPubKey (nSeller nfts) val
            ledgerTx <- submitTxConstraintsWith lookups tx
            void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
            Contract.logInfo @String "close transaction confirmed"


findSale :: (AsContractError e, ToJSON e) => (CurrencySymbol, TokenName) -> Contract w SaleSchema e (Maybe (TxOutRef, ChainIndexTxOut, NFTSale))
findSale (cs, tn) = do
    utxos <- Map.filter f <$> utxosTxOutTxAt (scriptAddress $ O2.buyValidator mp)
    return $ case Map.toList utxos of
        [(oref, (o, citx))] -> do
            nfts <- nftDatum (toTxOut o) $ \dh -> Map.lookup dh $ _citxData citx
            Just (oref, o, nfts)
        _           -> Nothing

  where
    f :: (ChainIndexTxOut, Plutus.ChainIndex.Tx.ChainIndexTx) -> Bool
    f (o, _) = valueOf (txOutValue $ toTxOut o) cs tn == 1


endpoints :: Contract () SaleSchema Text ()
endpoints = forever
          $ handleError logError
          $ awaitPromise
          $ start' `select` buy1
                   `select` buy2
                   `select` close'
  where
    start'          = endpoint @"start"          $ \nfts       -> startSale nfts
    buy1            = endpoint @"buy"            $ \bp         -> buy bp
    buy2            = endpoint @"buy'"           $ \(bp1, bp2) -> buy' (bp1, bp2)
    close'          = endpoint @"close"          $ \nfts       -> close nfts
