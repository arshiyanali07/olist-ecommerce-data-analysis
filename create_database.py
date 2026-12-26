import pandas as pd
import os
from sqlalchemy import create_engine

#1 Database connection 
engine = create_engine(
    "postgresql+psycopg2://postgres:Password@localhost:5432/ecommerce_db"
)

connection = engine.connect()
print("Database Connected Succesfully!")

#2 folder containing CSV files and load them into PostgreSQL

data_folder ="data"

for file in os.listdir(data_folder):
    df = pd.read_csv(os.path.join(data_folder,file))

    #create table name  from file name
    table_name = file.replace('.csv','')

    #Load data into PostgreSQL

    df.to_sql(table_name,engine, if_exists = 'replace',index = False
             )
    print(f"{table_name} is successfully ingested") 

#4 Close database connection

engine.dispose()