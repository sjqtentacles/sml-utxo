structure UtxoTests =
struct
  fun makeCoinbase txidStr value script =
    { version  = 0w1
    , inputs   = []
    , outputs  = [{value = IntInf.fromInt value, scriptPubKey = script}]
    , locktime = 0w0
    }

  fun makeSpend prevTxid prevIdx value script =
    { version  = 0w1
    , inputs   = [{ prevout   = {txid = prevTxid, index = prevIdx}
                  , scriptSig = ""
                  , sequence  = 0wxFFFFFFFF }]
    , outputs  = [{value = IntInf.fromInt value, scriptPubKey = script}]
    , locktime = 0w0
    }

  (* a tx spending one input but producing two outputs *)
  fun makeSpend2 prevTxid prevIdx (v1, s1) (v2, s2) =
    { version  = 0w1
    , inputs   = [{ prevout   = {txid = prevTxid, index = prevIdx}
                  , scriptSig = ""
                  , sequence  = 0wxFFFFFFFF }]
    , outputs  = [ {value = IntInf.fromInt v1, scriptPubKey = s1}
                 , {value = IntInf.fromInt v2, scriptPubKey = s2} ]
    , locktime = 0w0
    }

  val ii = IntInf.fromInt

  fun run () =
    let
      val u0 = Utxo.empty ()
    in
      Harness.section "UTXO coinbase";

      let
        val cb = makeCoinbase "genesis" 5000 "p2pk"
        val u1 = Utxo.apply u0 cb
        val cbTxid = Utxo.txid cb
      in
        Harness.checkInt "size after coinbase" (1, Utxo.size u1);
        Harness.check "lookup output 0 exists"
          (Option.isSome (Utxo.lookup u1 {txid = cbTxid, index = 0}));

        Harness.section "UTXO spend";
        let
          val spendTx = makeSpend cbTxid 0 4000 "p2pk2"
          val u2 = Utxo.apply u1 spendTx
          val spendTxid = Utxo.txid spendTx
        in
          Harness.checkInt "size after spend" (1, Utxo.size u2);
          Harness.check "old output spent" (not (Option.isSome (Utxo.lookup u2 {txid = cbTxid, index = 0})));
          Harness.check "new output created" (Option.isSome (Utxo.lookup u2 {txid = spendTxid, index = 0}));

          Harness.section "UTXO double spend";
          Harness.checkRaises "double spend raises"
            (fn () => Utxo.apply u2 (makeSpend cbTxid 0 1000 "p2pk3"))
        end;

        Harness.section "UTXO overspend";
        Harness.checkRaises "overspend raises"
          (fn () =>
            let
              val cb2 = makeCoinbase "genesis2" 1000 "p2pk"
              val u3 = Utxo.apply u0 cb2
              val cb2Txid = Utxo.txid cb2
              val overspend = { version  = 0w1
                              , inputs   = [{ prevout   = {txid = cb2Txid, index = 0}
                                            , scriptSig = ""
                                            , sequence  = 0wxFFFFFFFF }]
                              , outputs  = [{value = IntInf.fromInt 2000, scriptPubKey = "x"}]
                              , locktime = 0w0 }
            in
              Utxo.apply u3 overspend
            end);

        Harness.section "multi-output spend + fee + balance";
        let
          val cb = makeCoinbase "fund" 10000 "alice"
          val u1 = Utxo.apply u0 cb
          val cbId = Utxo.txid cb
          (* spend 10000 -> 6000 to bob + 3500 to alice (change); fee = 500 *)
          val spend = makeSpend2 cbId 0 (6000, "bob") (3500, "alice")
          val theFee = Utxo.fee u1 spend
          val u2 = Utxo.apply u1 spend
          val spId = Utxo.txid spend
        in
          Harness.check "fee = 500" (IntInf.compare (theFee, ii 500) = EQUAL);
          Harness.checkInt "two outputs created" (2, Utxo.size u2);
          Harness.check "output 0 exists" (Utxo.member u2 {txid = spId, index = 0});
          Harness.check "output 1 exists" (Utxo.member u2 {txid = spId, index = 1});
          Harness.check "total value 9500" (IntInf.compare (Utxo.totalValue u2, ii 9500) = EQUAL);
          Harness.check "balance to alice = 3500"
            (IntInf.compare (Utxo.balance u2 (fn s => s = "alice"), ii 3500) = EQUAL);
          Harness.check "balance to bob = 6000"
            (IntInf.compare (Utxo.balance u2 (fn s => s = "bob"), ii 6000) = EQUAL)
        end;

        Harness.section "zero fee";
        let
          val cb = makeCoinbase "z" 1000 "x"
          val u1 = Utxo.apply u0 cb
          val sp = makeSpend (Utxo.txid cb) 0 1000 "y"
        in
          Harness.check "fee = 0" (IntInf.compare (Utxo.fee u1 sp, ii 0) = EQUAL);
          Harness.check "coinbase fee = 0" (IntInf.compare (Utxo.fee u0 cb, ii 0) = EQUAL)
        end;

        Harness.section "applyBlock";
        let
          val cb = makeCoinbase "blk" 5000 "m"
          val sp = makeSpend (Utxo.txid cb) 0 4000 "n"
          val uB = Utxo.applyBlock u0 [cb, sp]
        in
          Harness.checkInt "block applied -> 1 utxo" (1, Utxo.size uB);
          Harness.check "spent output gone"
            (not (Utxo.member uB {txid = Utxo.txid cb, index = 0}));
          (* tryApplyBlock with a bad tx fails cleanly *)
          Harness.check "tryApplyBlock bad -> NONE"
            (not (Option.isSome (Utxo.tryApplyBlock u0 [sp])))   (* sp spends a non-existent output *)
        end;

        Harness.section "InvalidTx validation";
        let
          val noOut = { version = 0w1, inputs = [], outputs = [], locktime = 0w0 }
          val zeroVal = makeCoinbase "v" 0 "x"   (* value 0 -> non-positive *)
          val cb = makeCoinbase "d" 100 "x"
          val cbId = Utxo.txid cb
          val dupIn = { version = 0w1
                      , inputs = [ { prevout = {txid=cbId,index=0}, scriptSig="", sequence=0wxFFFFFFFF }
                                 , { prevout = {txid=cbId,index=0}, scriptSig="", sequence=0wxFFFFFFFF } ]
                      , outputs = [{value = ii 50, scriptPubKey = "y"}]
                      , locktime = 0w0 }
        in
          Harness.checkRaises "empty outputs raises" (fn () => Utxo.apply u0 noOut);
          Harness.checkRaises "zero output value raises" (fn () => Utxo.apply u0 zeroVal);
          Harness.checkRaises "duplicate input raises" (fn () => Utxo.validate dupIn);
          Harness.check "tryApply invalid -> NONE" (not (Option.isSome (Utxo.tryApply u0 noOut)))
        end;

        Harness.section "txid determinism + non-collision";
        let
          val a = makeCoinbase "t" 100 "alice"
          val b = makeCoinbase "t" 100 "alice"          (* identical -> same id *)
          val c = makeCoinbase "t" 100 "bob"            (* differs only by scriptPubKey *)
        in
          Harness.check "identical txs -> same id" (Utxo.txid a = Utxo.txid b);
          Harness.check "scriptPubKey changes id" (Utxo.txid a <> Utxo.txid c)
        end;

        Harness.section "txid covers every field unambiguously";
        let
          fun input (t, i, s, q) = { prevout = {txid = t, index = i}, scriptSig = s, sequence = q }
          fun output (v, s) = { value = v, scriptPubKey = s }
          fun tx (v, is, os, l) =
            { version = v, inputs = map input is, outputs = map output os, locktime = l } : Utxo.tx
          fun differ name (a, b) = Harness.check name (Utxo.txid a <> Utxo.txid b)
          fun pay s = tx (0w1, [], [(100, s)], 0w0)
          val one = [(1, "x")]
          fun from i = tx (0w1, [i], one, 0w0)
          val base = from ("A", 0, "s", 0w1)
        in
          (* SHA-256 of the encoding, computed with another implementation *)
          Harness.checkString "known id"
            ("e88864fc8ac81609f065ce189b06c73c61df3bfe8697135f404af39c5981ef19",
             Utxo.txid (tx (0w1, [("ab", ~1, "sig", 0wxFFFFFFFF)],
                            [(100, "alice"), (12345678901, "")], 0wx1F)));
          differ "scripts Aa and BB" (pay "Aa", pay "BB");
          differ "outpoints A:1,2B:0 and A:12,B:0"
            (tx (0w1, [("A",1,"",0w0), ("2B",0,"",0w0)], one, 0w0),
             tx (0w1, [("A",12,"",0w0), ("B",0,"",0w0)], one, 0w0));
          differ "separators inside a script"
            (pay "a;100|b", tx (0w1, [], [(100, "a"), (100, "b")], 0w0));
          differ "version" (pay "a", tx (0w2, [], [(100, "a")], 0w0));
          differ "locktime" (pay "a", tx (0w1, [], [(100, "a")], 0w1));
          differ "sequence" (base, from ("A", 0, "s", 0w2));
          differ "scriptSig" (base, from ("A", 0, "t", 0w1));
          differ "previous index" (base, from ("A", 1, "s", 0w1));
          differ "scriptSig moved into the txid" (from ("As", 0, "", 0w1), from ("A", 0, "s", 0w1))
        end;

        Harness.section "duplicate outputs are rejected";
        let
          val cb = makeCoinbase "c" 100 "alice"
          val u1 = Utxo.apply u0 cb
          val again = { version = 0w1, inputs = [], outputs = #outputs cb, locktime = 0w1 }
          val u2 = Utxo.apply u1 again
          val spent = Utxo.apply u1 (makeSpend (Utxo.txid cb) 0 100 "bob")
          fun raisesDup f = (ignore (f ()); false) handle Utxo.DuplicateOutput => true
          fun two s = { version = 0w1, inputs = [], locktime = 0w0
                      , outputs = [{value = ii 1, scriptPubKey = s}, {value = ii 2, scriptPubKey = s}] }
          val t2 = two "m"
          val half = Utxo.apply (Utxo.apply u0 t2) (makeSpend (Utxo.txid t2) 0 1 "n")
        in
          Harness.check "same coinbase twice raises" (raisesDup (fn () => Utxo.apply u1 cb));
          Harness.check "same coinbase twice in a block -> NONE"
            (not (Option.isSome (Utxo.tryApplyBlock u0 [cb, cb])));
          Harness.check "partly spent transaction still counts"
            (raisesDup (fn () => Utxo.apply half t2));
          Harness.checkInt "a different locktime makes it another coinbase" (2, Utxo.size u2);
          Harness.check "and both coins count" (IntInf.compare (Utxo.totalValue u2, ii 200) = EQUAL);
          Harness.checkInt "allowed again once fully spent" (2, Utxo.size (Utxo.apply spent cb))
        end;

        Harness.section "fee rejects what apply rejects";
        let
          val cb = makeCoinbase "f" 100 "x"
          val u1 = Utxo.apply u0 cb
          val cbId = Utxo.txid cb
          val i0 = { prevout = {txid = cbId, index = 0}, scriptSig = "", sequence = 0w0 }
          val dup = { version = 0w1, inputs = [i0, i0], locktime = 0w0
                    , outputs = [{value = ii 50, scriptPubKey = "y"}] }
          fun result f = IntInf.toString (f ())
            handle Utxo.InvalidTx s => "InvalidTx " ^ s | Utxo.Overspend => "Overspend"
                 | Utxo.DoubleSpend => "DoubleSpend"
        in
          Harness.checkString "duplicate input" ("InvalidTx duplicate input", result (fn () => Utxo.fee u1 dup));
          Harness.checkString "overspend" ("Overspend", result (fn () => Utxo.fee u1 (makeSpend cbId 0 101 "y")));
          Harness.checkString "exact spend" ("0", result (fn () => Utxo.fee u1 (makeSpend cbId 0 100 "y")));
          Harness.checkString "missing input" ("DoubleSpend", result (fn () => Utxo.fee u0 (makeSpend cbId 0 1 "y")));
          Harness.checkString "coinbase without outputs" ("InvalidTx no outputs",
            result (fn () => Utxo.fee u0 { version = 0w1, inputs = [], outputs = [], locktime = 0w0 }))
        end
      end
    end
end
