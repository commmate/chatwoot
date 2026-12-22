import helpUrls from '../../../../config/feature_help_urls.yml';

export function getHelpUrlForFeature(featureName) {
  if (!window.globalConfig?.IS_ENTERPRISE) return undefined;
  return helpUrls[featureName];
}
