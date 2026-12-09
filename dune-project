(lang dune 3.15)

(cram enable)

(generate_opam_files true)

(name octez-vanity-gpu)

(package
 (name octez-vanity-gpu)
 (synopsis "GPU vanity search for Tezos protocol hashes and protocol-originated KT1 addresses")
 (description
  "Drop-in GPU replacement for the CPU vanity hasher used in Tezos protocol releases (octez-vanity-gpu), and a search for the seed text of contracts the protocol originates itself, such as CLST (octez-vanity-kt1). Written with the Sarek GPU DSL.")
 (depends
  (ocaml (>= 5.4.0))
  spoc
  sarek
  sarek-cuda
  sarek-hip
  digestif
  zarith
  cmdliner
  (alcotest :with-test)
  (qcheck-core :with-test)
  (qcheck-alcotest :with-test)))
