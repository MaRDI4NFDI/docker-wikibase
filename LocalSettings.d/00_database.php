<?php

use MediaWiki\Logger\LoggerFactory;

$wgDBname = 'my_wiki';
$host = $_SERVER['HTTP_HOST'] ?? false;
if ( defined( 'MW_DB' ) ) {
	// Set $wikiId from the defined constant 'MW_DB' that is set by maintenance scripts.
	$wgDBname = MW_DB;
} elseif ( $host === false ) {
	$logger = LoggerFactory::getInstance( 'MaRDIconf' );
	$logger->warning( 'Server name not set. Falling back to my_wiki.' );
} elseif ( str_contains( $host, 'swmath' ) ) {
	$wgDBname = 'wiki_swmath';
} elseif ( str_contains( $host, 'p2.staging' ) ) {
    $wgDBname = 'staging_wiki';
} elseif ( str_contains( $host, '.wik' ) ) {
	$wikibase_host = getenv( 'WIKIBASE_HOST' );
	if ( preg_match( '/^([0-9a-z-]+)\.(wik.*?)' . $wikibase_host . '$/', $host, $match ) !== 1 ) {
		die( "Server name $host does not match the patterns for wikis." );
	}
	$lang = str_replace( '-', '_', $match[1] );
	$suffix = str_replace( '.', '', $match[2] );
	$candidate = $lang . $suffix;

	// Language wikis that actually exist as databases.
	// When de.wiki / en.wiki go live, create the database and add
	// 'dewiki' / 'enwiki' here so requests are no longer rejected.
	$knownLanguageWikis = [];
	if ( !in_array( $candidate, $knownLanguageWikis, true ) ) {
		http_response_code( 404 );
		die( "No wiki configured for server name $host." );
	}
	$wgDBname = $candidate;
}

/** Set language code */
if ( preg_match( '/^([a-z_]+)(wik.*?)$/', $wgDBname, $match ) === 1 ) {
	$lang = str_replace( '_', '-', $match[1] );
	if ( LanguageCode::isWellFormedLanguageTag( $lang ) ) {
		$wgLanguageCode = $lang;
	}
	// fall back to english otherwise
}

if ( getenv('DB_PRIMARY_IP') && getenv('DB_SECONDARY_IP') ) {
	$wgLBFactoryConf = array(

		'class' => 'LBFactoryMulti',

		'sectionsByDB' => array(),

		'sectionLoads' => array(
			'DEFAULT' => array(
				// Nonzero, so reads fall back to the primary while the replica is down.
				getenv('DB_PRIMARY_IP') => 1,
				getenv('DB_SECONDARY_IP') => 100,
			),
		),

		'serverTemplate' => array(
			'dbname'     => $wgDBname,
			'user'       => $wgDBuser,
			'password'   => $wgDBpassword,
			'type'       => 'mysql',
			'flags'      => DBO_DEFAULT,
			'max lag'    => 30,
		),
	);
}