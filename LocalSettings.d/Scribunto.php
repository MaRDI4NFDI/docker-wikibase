<?php
## Scribunto 
wfLoadExtension( 'Scribunto' );
$wgScribuntoDefaultEngine = 'luastandalone';
$wgExpensiveParserFunctionLimit=250;

$wgHooks['ApiCheckCanExecute'][] = static function ( $module, $user, &$message ) {
	if ( $module->getModuleName() === 'scribunto-console' && !$user->isAllowed( 'edit' ) ) {
		$message = 'apierror-permissiondenied-generic';
		return false;
	}
	return true;
};
