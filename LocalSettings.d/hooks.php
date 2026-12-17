<?php
use MediaWiki\Title\Title; 
use MediaWiki\MediaWikiServices;
use MediaWiki\Content\Renderer\ContentParseParams;
use MediaWiki\Content\WikitextContent;

// Runs for both parsers, unlike ParserBeforeInternalParse (T352453)
$wgHooks['ContentGetParserOutput'][] = static function (
	$content, $title, $revId, $options, $generateHtml, &$output
) {
	if ( !$content instanceof WikitextContent || $content->getText() !== '' || !$title->exists() ) {
		return true;
	}
	$output = MediaWikiServices::getInstance()->getContentHandlerFactory()
		->getContentHandler( CONTENT_MODEL_WIKITEXT )
		->getParserOutput(
			new WikitextContent( '{{global}}' ),
			new ContentParseParams( $title, $revId, $options, $generateHtml )
		);
	return false;
};

$wgHooks['ArticleViewHeader'][] = function ( Article &$article ) {
        $title = $article->getTitle();
        if ( $title->getNamespace() != 120 ) {
                return true;
        }
        try {
                $entity = \Wikibase\Repo\WikibaseRepo::getEntityLookup()->getEntity( new \Wikibase\DataModel\Entity\ItemId( $title->getText() ) );
                $siteLink = $entity->getSiteLinkList()->getBySiteId( 'mardi' );
                $name = $siteLink->getPageName();
        } catch ( Throwable $e ) {
                $name = '';
        }

        $article->getContext()->getOutput()->addWikiTextAsContent( "{{ItemWarning|$name}}" );
        return true;
};


$wgHooks['ShowSearchHitTitle'][] = function ( Title &$title, &$titleSnippet ) {
	$dbr = MediaWikiServices::getInstance()->getConnectionProvider()->getReplicaDatabase();
	$displayTitle = $dbr->selectField( 'page_props', 'pp_value', [
		'pp_propname' => 'displaytitle',
		'pp_page' => $title->getArticleId()
	] );
	if ( $displayTitle ) {
		$titleSnippet = $displayTitle;
	}
};
