{
  mkShell,
  attic-client,
  attic-server,
  python3,
  nixpkgs-fmt,
  terraform,
  dnsutils,
}:
mkShell {

  buildInputs = [
    attic-client
    attic-server
    nixpkgs-fmt
    dnsutils
    terraform
    (python3.withPackages (p: [
      # json
      # base64
      # sys
    ]))
  ];
  shellHook = ''
    echo '
    **********************************************************************
    **********************************************************************

      Attic Deployment Kit:


      deploy
        * deploys 

          following env vars can be set to enable extra output in tests:
          - DEBUG=True - enable debug logging
          - DEBUG_PLOT=True - plot graphs processed by split_paths.py and
              subcomponent.py
          - DEBUG_PLOT_IMAGE_VIEWER=$PATH_OF_IMAGE_VIEWER_APP - app used to
              display plots (default: gwenview)
          - DEBUG_PLOT_SAVE_BASE_NAME=$SOME_NAME - if set, plots will be saved
              to files instead of displayed with image viewer

    **********************************************************************
    **********************************************************************
    '
  '';
}
