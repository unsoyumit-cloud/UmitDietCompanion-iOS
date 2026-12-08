#!/usr/bin/env python3
"""Compile production catalog, migration and meal persistence against isolated SQLite."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
app=root/'UmitDietCompanion'
persistence=(app/'Services/PersistenceService.swift').read_text()
manager=(app/'Utilities/DatabaseManager.swift').read_text()
def function(src, needle):
    start=src.index(needle)
    brace=src.index('{',start)
    depth=1; end=brace+1
    while depth:
        if src[end]=='{':depth+=1
        if src[end]=='}':depth-=1
        end+=1
    return src[start:end]
methods='\n'.join(function(persistence,n) for n in [
    '    static func updateCatalogMeal(', '    static func updateMealType(', '    static func saveCatalogMeal(', '    static func saveMeal(', '    static func saveMealAnalysis(',
    '    static func loadMealAnalysis(', '    static func deleteMeal(',
    '    static func loadCustomFoods(', '    static func saveCustomFoods(',
    '    private static func bindDate(', '    private static func bindText(',
    '    private static func bindInt(', '    private static func bindDouble('])
migration=function(manager,'    private func migrateToVersion15(').replace('private func','func',1)+'\n'+function(manager,'    private func migrateToVersion16(').replace('private func','func',1)
fixture=r'''
import Foundation
import SQLite3
@MainActor final class ReminderService {
 static let shared = ReminderService()
 func refresh() async {}
 nonisolated static func mealsChanged() {}
}
final class TestDatabase {
 static let shared = TestDatabase()
 var db: OpaquePointer?
 init() {
  precondition(sqlite3_open(":memory:", &db)==SQLITE_OK)
  precondition(execute("""
  PRAGMA foreign_keys=ON;
  CREATE TABLE meals(id TEXT PRIMARY KEY,meal_type TEXT,source TEXT,food_description TEXT,created_at REAL);
  CREATE TABLE meal_analysis(meal_id TEXT PRIMARY KEY REFERENCES meals(id) ON DELETE CASCADE,
  calories REAL NOT NULL,protein REAL NOT NULL,carbohydrates REAL NOT NULL,fat REAL NOT NULL,fiber REAL NOT NULL,
  confidence TEXT NOT NULL,protein_score INTEGER NOT NULL,fiber_score INTEGER NOT NULL,overall_score INTEGER NOT NULL,
  detected_foods_json TEXT NOT NULL,component_nutrition_json TEXT);
  INSERT INTO meals VALUES('legacy','lunch','manual','Original meal',123);
  INSERT INTO meal_analysis VALUES('legacy',123,4,5,6,7,'medium',2,3,4,'[]',NULL);
  """))
 }
 func execute(_ sql: String) -> Bool { sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK }
 func withDatabase<T>(_ body:(OpaquePointer)throws->T) rethrows -> T? { try body(db!) }
 func scalar(_ sql:String)->Double {
  var s:OpaquePointer?;precondition(sqlite3_prepare_v2(db,sql,-1,&s,nil)==SQLITE_OK)
  defer{sqlite3_finalize(s)};precondition(sqlite3_step(s)==SQLITE_ROW);return sqlite3_column_double(s,0)
 }
'''
fixture+=migration+'\n}\nenum PersistenceService {\n static let database=TestDatabase.shared\n private static let sqliteTransient=unsafeBitCast(-1,to:sqlite3_destructor_type.self)\n'+methods+'\n}\n'
tests=r'''
import Foundation
import SQLite3
@main struct Run {
 @MainActor static func main() throws {
  var count=0
  func check(_ label:String,_ condition:@autoclosure()->Bool) {
   precondition(condition(),label);count+=1;print("PASS",label)
  }
  let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
  let foods=try FoodCatalogStore.decode(data)
  check("393 Zindivo foods decode",foods.count==393)
  let databaseFoods=try FoodCatalogStore.loadDatabase(at:URL(fileURLWithPath:CommandLine.arguments[2]))
  check("bundled SQLite matches exported JSON",databaseFoods.sorted{$0.id<$1.id}==foods.sorted{$0.id<$1.id})
  check("private history not bundled",foods.allSatisfy{$0.sourceName=="Zindivo reference recipe" || $0.sourceName=="USDA FoodData Central" || $0.sourceName=="Zindivo user-provided reference" || $0.sourceName=="Pınar manufacturer nutrition label" || $0.sourceName=="Public Health England CoFID 2021"})
  let labne = foods.first{$0.id=="zindivo-label-pinar-labne"}!
  check("branded labne found by generic and product name",labne.matches("labne") && labne.matches("Pınar Labne"))
  check("manufacturer label has unknown fiber and known macros",labne.caloriesPer100g==194 && labne.proteinPer100g==4.5 && labne.fiberPer100g==nil && labne.method=="manufacturer_label")
  var labneItem = CatalogMealItem(category:.dairy);labneItem.select(labne);labneItem.quantityText="20"
  let labelNutrition = try CatalogMealBuilder.nutrition(items:[labneItem])
  check("20 g label portion scales correctly",abs(labelNutrition.calories!-38.8)<0.00001 && labelNutrition.fiber==nil)
  check("new foods searchable with Turkish and ASCII names",foods.contains{$0.matches("cavdar") && $0.category == .bread} && foods.contains{$0.matches("kuru uzum")} && foods.contains{$0.matches("ketcap")})
  let soup=foods.first{$0.name=="Mercimek çorbası"}!
  let kofte=foods.first{$0.name=="Kadınbudu köfte"}!
  let cucumber=foods.first{$0.name=="Salatalık"}!
  check("Turkish diacritic-insensitive search",kofte.matches("KADINBUDU KOFTE"))
  check("cucumber synonym",cucumber.matches("hıyar") && cucumber.matches("hiyar"))
  check("all query tokens required",!cucumber.matches("hiyar corba"))
  check("breakfast categories",FoodCategory.defaults(for:.breakfast)==[.eggs,.dairy,.bread])
  var a=CatalogMealItem(category:.soup);a.select(soup)
  check("one bowl mass and energy",a.grams==250 && abs(a.calories!-158.55)<0.00001)
  a.quantityText="0,5"
  check("fractional local decimal input",a.grams==125 && abs(a.calories!-79.275)<0.00001)
  a.switchUnit(toGrams:true)
  check("switching to grams preserves energy",a.quantity==125 && abs(a.calories!-79.275)<0.00001)
  a.switchUnit(toGrams:false)
  check("switching back preserves quantity",a.quantity==0.5)
  for invalid in ["0","-1","nan","inf","100001",""] {
   a.quantityText=invalid
   check("invalid amount rejected: \(invalid)",a.grams==nil)
  }
  a.select(soup)
  var b=CatalogMealItem(category:.main);b.select(kofte);b.quantityText="2"
  let known=try CatalogMealBuilder.nutrition(items:[a,b])
  check("known fiber is summed",abs(known.fiber!-7.1384)<0.00001)
  var missing=kofte;missing.fiberPer100g=nil;b.food=missing
  var unknownSoup=soup;unknownSoup.fiberPer100g=nil;a.food=unknownSoup
  let n=try CatalogMealBuilder.nutrition(items:[a,b])
  check("multiple foods scale and sum",abs(n.calories!-503.622)<0.00001)
  check("unknown fiber stays missing",n.fiber==nil && n.componentNutrition!.allSatisfy{$0.fiber==nil})
  let olives=foods.first{$0.name=="Yeşil zeytin"}!
  var o=CatalogMealItem(category:.sides);o.select(olives)
  check("five-piece source serving retains correct mass",o.quantity==5 && abs(o.grams!-13.5)<0.00001)
  let db=TestDatabase.shared
  check("legacy migration succeeds",db.migrateToVersion15())
  check("custom foods table migration succeeds",db.migrateToVersion16())
  check("custom foods table migration is idempotent",db.migrateToVersion16())
  check("legacy row preserved",db.scalar("SELECT calories FROM meal_analysis WHERE meal_id='legacy'")==123)
  check("nullable fiber schema",db.scalar("SELECT \"notnull\" FROM pragma_table_info('meal_analysis') WHERE name='fiber'")==0)
  let date=Date(timeIntervalSince1970:1793880000)
  let revisionBefore=MealLogState.shared.revision
  let meal=try CatalogMealBuilder.save(items:[a,b],type:.dinner,date:date)
  check("successful save invalidates local energy views",MealLogState.shared.revision==revisionBefore+1)
  let loaded=PersistenceService.loadMealAnalysis(for:meal.id)!
  check("saved meal reopens with correct nutrition",abs(loaded.nutrition!.calories!-503.622)<0.00001)
  check("fiber persisted as SQL NULL",db.scalar("SELECT fiber IS NULL FROM meal_analysis WHERE meal_id='\(meal.id)'")==1)
  check("fiber remains nil after reopening",loaded.nutrition!.fiber==nil)
  check("food source and optional fiber survive JSON",loaded.nutrition!.componentNutrition!.first!.sourceName=="Zindivo reference recipe" && loaded.nutrition!.componentNutrition!.first!.fiber==nil)
  check("selected meal date preserved",db.scalar("SELECT created_at FROM meals WHERE id='\(meal.id)'")==date.timeIntervalSince1970)
  check("selected dinner type preserved",db.scalar("SELECT meal_type='dinner' FROM meals WHERE id='\(meal.id)'")==1)
  let before=db.scalar("SELECT count(*) FROM meals")
  let failedRevision=MealLogState.shared.revision
  precondition(db.execute("CREATE TEMP TRIGGER block_analysis BEFORE INSERT ON meal_analysis BEGIN SELECT RAISE(ABORT,'simulated failure'); END;"))
  do { _=try CatalogMealBuilder.save(items:[a],type:.lunch,date:date);preconditionFailure("Expected save failure") }
  catch { check("failed analysis rolls back the meal",db.scalar("SELECT count(*) FROM meals")==before) }
  check("failed save does not publish an energy update",MealLogState.shared.revision==failedRevision)
  precondition(db.execute("DROP TRIGGER block_analysis;"))
  var restored = CatalogMealBuilder.editableItems(from: loaded.nutrition, foods: foods)!
  let roundTrip = try CatalogMealBuilder.nutrition(items: restored)
  check("editor preserves saved calories and unknown fiber", abs(roundTrip.calories! - loaded.nutrition!.calories!) < 0.000001 && roundTrip.fiber == nil)
  check("legacy meal without components is not guessed", CatalogMealBuilder.editableItems(from: nil) == nil)
  let tombik = foods.first{$0.id == "zindivo-proxy-tombik-bread"}!
  check("tombik and doner bread search",tombik.matches("tombik ekmek") && tombik.matches("döner ekmeği"))
  check("tombik reference is explicit and measured in grams", tombik.method == "reference_proxy" && tombik.unit == "g" && tombik.gramsPerUnit == 1)
  var bread = CatalogMealItem(category: .bread); bread.select(tombik); bread.quantityText = "80"
  restored.append(bread)
  let editRevision = MealLogState.shared.revision
  let edited = try CatalogMealBuilder.save(items: restored, type: .lunch, date: Date(), replacing: meal)
  check("adding food edits the same meal",edited.id == meal.id && edited.createdAt == meal.createdAt && edited.source == meal.source && db.scalar("SELECT count(*) FROM meals") == before)
  let expectedEdited = loaded.nutrition!.calories! + bread.calories!
  check("added food increases saved intake exactly once",abs(PersistenceService.loadMealAnalysis(for:meal.id)!.nutrition!.calories! - expectedEdited) < 0.000001)
  check("editing publishes one energy refresh",MealLogState.shared.revision == editRevision + 1)
  precondition(db.execute("CREATE TEMP TRIGGER block_edit BEFORE INSERT ON meal_analysis BEGIN SELECT RAISE(ABORT,'simulated edit failure'); END;"))
  let failedEditRevision = MealLogState.shared.revision
  do { _ = try CatalogMealBuilder.save(items:[a],type:.breakfast,date:Date(),replacing:edited); preconditionFailure("Expected edit failure") }
  catch { check("failed edit keeps previous calories",abs(PersistenceService.loadMealAnalysis(for:meal.id)!.nutrition!.calories! - expectedEdited) < 0.000001) }
  check("failed edit rolls back meal grouping",db.scalar("SELECT meal_type='lunch' FROM meals WHERE id='\(meal.id)'")==1)
  check("failed edit does not publish an energy refresh",MealLogState.shared.revision==failedEditRevision)
  precondition(db.execute("DROP TRIGGER block_edit;"))
  restored.removeLast()
  restored[0].quantityText = String(restored[0].grams! / 2)
  let reduced = try CatalogMealBuilder.save(items:restored,type:.dinner,date:Date(),replacing:edited)
  check("food removal and portion edit replace rather than append",PersistenceService.loadMealAnalysis(for:reduced.id)!.nutrition!.componentNutrition!.count==2 && PersistenceService.loadMealAnalysis(for:reduced.id)!.nutrition!.calories! < loaded.nutrition!.calories!)
  let deleteRevision=MealLogState.shared.revision
  let analysisBeforeEdit = PersistenceService.loadMealAnalysis(for: meal.id)?.nutrition?.calories
  let descriptionBeforeEdit = db.scalar("SELECT length(food_description) FROM meals WHERE id='\(meal.id.uuidString)'")
  check("meal type can change to snack", PersistenceService.updateMealType(id: meal.id, type: .snack))
  check("meal moved without duplication", db.scalar("SELECT count(*) FROM meals WHERE id='\(meal.id.uuidString)' AND meal_type='snack'")==1)
  check("editing preserves nutrition", PersistenceService.loadMealAnalysis(for: meal.id)?.nutrition?.calories == analysisBeforeEdit)
  check("editing preserves food description", db.scalar("SELECT length(food_description) FROM meals WHERE id='\(meal.id.uuidString)'")==descriptionBeforeEdit)
  check("editing preserves timestamp", db.scalar("SELECT created_at FROM meals WHERE id='\(meal.id.uuidString)'")==meal.createdAt.timeIntervalSince1970)
  check("missing meal cannot be updated", !PersistenceService.updateMealType(id: UUID(), type: .snack))
  PersistenceService.deleteMeal(meal)
  check("deletion invalidates local energy views",MealLogState.shared.revision==deleteRevision+1)
  check("deleting a meal removes analysis",PersistenceService.loadMealAnalysis(for:meal.id)==nil)
  check("legacy unrelated meal survives deletion",db.scalar("SELECT count(*) FROM meals WHERE id='legacy'")==1)
  let suite="ZindivoCatalogTests-\(UUID())";let defaults=UserDefaults(suiteName:suite)!
  defer{defaults.removePersistentDomain(forName:suite)}
  var custom=cucumber;custom.id="custom-test";custom.sourceName="Custom food";custom.sourceURL=nil;custom.fiberPer100g=0
  let store=FoodCatalogStore(defaults:defaults,exportCustomFoods:false,libraryURL:URL(fileURLWithPath:CommandLine.arguments[2]));try store.addCustom(custom)
  let reopened=FoodCatalogStore(defaults:defaults,exportCustomFoods:false,libraryURL:URL(fileURLWithPath:CommandLine.arguments[2]))
  check("custom foods survive reopening",reopened.foods.contains{$0.id==custom.id && $0.fiberPer100g==0})

  check("custom food persisted in SQLite",db.scalar("SELECT count(*) FROM custom_foods WHERE id='custom-test'")==1)
  check("new custom food does not use preferences",defaults.data(forKey:"zindivo.customFoods.v1")==nil)
  var old=custom;old.id="legacy-custom";old.name="Legacy food";old.fiberPer100g=nil
  defaults.set(try JSONEncoder().encode([old]),forKey:"zindivo.customFoods.v1")
  let migrated=FoodCatalogStore(defaults:defaults,exportCustomFoods:false,libraryURL:URL(fileURLWithPath:CommandLine.arguments[2]))
  check("old preference imported and read back",migrated.foods.contains{$0.id==old.id && $0.fiberPer100g==nil} && db.scalar("SELECT fiber_per100g IS NULL FROM custom_foods WHERE id='legacy-custom'")==1)
  check("old preference removed only after committed migration",defaults.data(forKey:"zindivo.customFoods.v1")==nil)
  defaults.set(try JSONEncoder().encode([old]),forKey:"zindivo.customFoods.v1")
  let repeated=FoodCatalogStore(defaults:defaults,exportCustomFoods:false,libraryURL:URL(fileURLWithPath:CommandLine.arguments[2]))
  check("migration retries do not duplicate records",repeated.foods.filter{$0.id==old.id}.count==1 && db.scalar("SELECT count(*) FROM custom_foods WHERE id='legacy-custom'")==1)
  var stale=old;stale.caloriesPer100g=999
  try PersistenceService.saveCustomFoods([stale],ignoringExisting:true)
  check("legacy import cannot overwrite a current row",db.scalar("SELECT calories_per100g FROM custom_foods WHERE id='legacy-custom'")==old.caloriesPer100g)
  var valid=custom;valid.id="atomic-valid"
  var blocked=custom;blocked.id="atomic-blocked"
  precondition(db.execute("CREATE TEMP TRIGGER block_custom BEFORE INSERT ON custom_foods WHEN NEW.id='atomic-blocked' BEGIN SELECT RAISE(ABORT,'simulated failure'); END;"))
  defaults.set(try JSONEncoder().encode([valid,blocked]),forKey:"zindivo.customFoods.v1")
  let failedImport=FoodCatalogStore(defaults:defaults,exportCustomFoods:false,libraryURL:URL(fileURLWithPath:CommandLine.arguments[2]))
  check("failed migration keeps legacy source and visible data",defaults.data(forKey:"zindivo.customFoods.v1") != nil && failedImport.foods.contains{$0.id==blocked.id})
  check("committed custom foods stay visible after failed legacy migration",failedImport.foods.contains{$0.id==custom.id})
  check("failed migration rolls back all imported rows",db.scalar("SELECT count(*) FROM custom_foods WHERE id IN ('atomic-valid','atomic-blocked')")==0)
  let beforeCount=repeated.foods.count
  do { try repeated.addCustom(blocked);preconditionFailure("Expected failed custom save") }
  catch { check("failed save is not shown as saved",repeated.foods.count==beforeCount && !repeated.foods.contains{$0.id==blocked.id}) }
  precondition(db.execute("DROP TRIGGER block_custom"))
  defaults.removeObject(forKey:"zindivo.customFoods.v1")
  var promoted=custom;promoted.id="zindivo-user-reference";promoted.sourceName="Zindivo user-provided reference"
  check("promoted and personal copy share the same reference",FoodCatalogStore.sameReference(promoted,custom))
  promoted.fiberPer100g=nil
  check("unknown fiber is distinct from a real zero",!FoodCatalogStore.sameReference(promoted,custom))


  var existingReference=foods.first{$0.method=="user_provided"}!
  existingReference.id="custom-promoted-copy";existingReference.sourceName="Custom food"
  try PersistenceService.saveCustomFoods([existingReference])
  let merged=FoodCatalogStore(defaults:defaults,exportCustomFoods:false,libraryURL:URL(fileURLWithPath:CommandLine.arguments[2]))
  let matches=merged.foods.filter{FoodCatalogStore.sameReference($0,existingReference)}
  check("promoted custom food appears only once",matches.count==1 && matches[0].id==existingReference.id && matches[0].sourceName=="Custom food")

  var c=CatalogMealItem(category:.produce);c.select(custom)
  check("known zero fiber remains zero",try CatalogMealBuilder.nutrition(items:[c]).fiber==0)
  var bad=soup;bad.gramsPerUnit=0
  do { _=try FoodCatalogStore.decode(JSONEncoder().encode([bad]));preconditionFailure("Expected validation failure") }
  catch { check("invalid source portion rejected",true) }
  print("RESULT",count,"passed")
 }
}
'''
tests=tests.replace('check("known zero fiber remains zero",try CatalogMealBuilder.nutrition(items:[c]).fiber==0)','let customNutrition=try CatalogMealBuilder.nutrition(items:[c]);check("known zero fiber remains zero",customNutrition.fiber==0)')
with tempfile.TemporaryDirectory(prefix='zindivo-catalog-check-') as t:
 w=Path(t)
 models=(app/'Screens/Nutrition/MealAnalysisModels.swift').read_text().split('// MARK: - Meal Analysis Input')[0].replace('import UIKit','import Foundation')
 (w/'IconModels.swift').write_text(models)
 analyzer=(app/'Screens/Nutrition/MealAnalyzer.swift').read_text()
 (w/'AnalysisModels.swift').write_text('import Foundation\n'+analyzer[analyzer.index('enum MealAnalysisStatus'):])
 (w/'Fixture.swift').write_text(fixture)
 (w/'Run.swift').write_text(tests)
 sources=[app/'Screens/Nutrition'/f for f in ['FoodCatalog.swift','Meal.swift','MealNutritionAnalysis.swift','MealQualityCalculator.swift','MealLogState.swift']]
 subprocess.run(['swiftc','-parse-as-library','-module-cache-path',str(w/'module-cache'),*map(str,sources),
                 *map(str,w.glob('*.swift')),'-o',str(w/'checks')],check=True)
 subprocess.run([str(w/'checks'),str(root/'Documentation/Food-Library/Zindivo-Food-Library.json'),str(app/'Resources/Nutrition/ZindivoFoodLibrary.sqlite')],check=True)

