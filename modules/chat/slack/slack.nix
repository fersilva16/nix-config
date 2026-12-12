# The Slack app.
{ mkUserModule, ... }:
mkUserModule {
  name = "slack";
  casks = [ "slack" ];
}
